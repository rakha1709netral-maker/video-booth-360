package id.booth360.videobooth

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaExtractor
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.os.Build
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.audio.SpeedProvider
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.effect.RgbAdjustment
import androidx.media3.effect.HslAdjustment
import androidx.media3.effect.Contrast
import androidx.media3.transformer.Composition
import androidx.media3.transformer.Codec
import androidx.media3.transformer.FrameworkMuxer
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EncoderSelector
import androidx.media3.transformer.EncoderUtil
import androidx.media3.transformer.VideoEncoderSettings
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.muxer.Muxer
import androidx.media3.muxer.BufferInfo
import com.google.common.collect.ImmutableList
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.min
import kotlin.math.roundToLong

@UnstableApi
class BoothRenderer(private val context: Context) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var sink: EventChannel.EventSink? = null
    private var transformer: Transformer? = null
    private var pending: MethodChannel.Result? = null
    private var jobId: String? = null
    private var overlayBitmap: Bitmap? = null
    private var cancelled = AtomicBoolean(false)
    private var temporary = emptyList<File>()
    private var progressBase = 0.0
    private var progressScale = 1.0
    private var outputWidthAlignment = 1
    private var outputHeightAlignment = 1
    private var portraitOutput = true
    private var requestedWidth = 0

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) { sink = events }
    override fun onCancel(arguments: Any?) { sink = null }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "probe" -> worker.execute {
                try { val value = probe(call.argument<String>("path")!!); main.post { result.success(value) } }
                catch (e: Exception) { main.post { result.error("PROBE_FAILED", e.message, null) } }
            }
            "freeBytes" -> result.success(File(call.argument<String>("path")!!).usableSpace)
            "render" -> {
                if (pending != null) { result.error("BUSY", "Satu render masih berjalan.", null); return }
                pending = result
                jobId = call.argument<String>("jobId")!!
                cancelled = AtomicBoolean(false)
                val currentId = jobId
                val token = cancelled
                val recipe = call.argument<Map<String, Any?>>("recipe")!!
                portraitOutput = (recipe["width"] as Number).toInt() < (recipe["height"] as Number).toInt()
                requestedWidth = (recipe["width"] as Number).toInt()
                outputWidthAlignment = 1; outputHeightAlignment = 1
                val boomerang = recipe["boomerang"] == true
                val output = call.argument<String>("outputPath")!!
                val forward = File("$output.forward.mp4")
                val reverse = File("$output.reverse.mp4")
                temporary = if (boomerang) listOf(forward, reverse) else emptyList()
                worker.execute {
                    try {
                        val composition = compose(call.argument<String>("sourcePath")!!,
                            if (boomerang) recipe + ("musicPath" to null) else recipe)
                        @Suppress("UNCHECKED_CAST")
                        val parts = recipe["segments"] as List<Map<String, Number>>
                        val outputDurationUs = parts.sumOf { it["sourceMs"]!!.toDouble() * 1000 / it["speed"]!!.toDouble() }.roundToLong()
                        main.post {
                            if (token.get() || jobId != currentId || pending == null) return@post
                            try {
                                export(composition, if (boomerang) forward.absolutePath else output,
                                    outputDurationUs, 0.0, if (boomerang) .45 else 1.0,
                                    if (boomerang) (recipe["width"] as Number).toInt() else null) {
                                    if (!boomerang) verifyExport(output, token)
                                    else worker.execute {
                                        try {
                                            ReverseEncoder.encode(forward.absolutePath, reverse.absolutePath,
                                                outputDurationUs, (recipe["fps"] as Number).toInt(), token) { value ->
                                                main.post { if (!token.get()) sink?.success(mapOf("jobId" to currentId, "progress" to .45 + .1 * value)) }
                                            }
                                            check(!token.get()) { "Render dibatalkan." }
                                            val combined = compose(forward.absolutePath, recipe, reverse.absolutePath)
                                            main.post {
                                                if (!token.get()) try {
                                                    export(combined, output, outputDurationUs * 2, .55, .45) { verifyExport(output, token) }
                                                } catch (e: Exception) { finish(e.message ?: "Penggabungan boomerang gagal.") }
                                            }
                                        } catch (e: Exception) { main.post { if (!token.get()) finish(e.message ?: "Reverse gagal.") } }
                                    }
                                }
                            } catch (e: Exception) { finish(e.message ?: "Render gagal.") }
                        }
                    } catch (e: Exception) { main.post { if (!token.get()) finish(e.message ?: "Media tidak valid.") } }
                }
            }
            "cancel" -> { cancelled.set(true); transformer?.cancel(); finish("Render dibatalkan."); result.success(null) }
            else -> result.notImplemented()
        }
    }

    private fun export(composition: Composition, output: String, durationUs: Long,
                       base: Double, scale: Double, intraWidth: Int? = null, completed: () -> Unit) {
        main.removeCallbacks(progressTick)
        progressBase = base; progressScale = scale
        val token = cancelled
        File(output).delete()
        val builder = Transformer.Builder(context).setMuxerFactory(boundedMuxer(durationUs))
            .setVideoMimeType(MimeTypes.VIDEO_H264).setAudioMimeType(MimeTypes.AUDIO_AAC)
        if (intraWidth != null) {
            val bitrate = when (intraWidth) { 720 -> 16_000_000; 2160 -> 64_000_000; else -> 32_000_000 }
            builder.setEncoderFactory(DefaultEncoderFactory.Builder(context)
                .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder()
                    .setiFrameIntervalSeconds(0f).setBitrate(bitrate).build()).build())
        } else if (base > 0) {
            // Re-encode the combined file to normal GOPs, avoiding a large all-I
            // delivery file and keeping the bounded final duration authoritative.
            val encoderBuilder = DefaultEncoderFactory.Builder(context)
            // The Redmi Note 10S hardware AVC encoder intermittently emits
            // zero-filled samples near the end of long 1080p exports.
            if (requestedWidth == 1080 && Build.MODEL.equals("M2101K7BNY", ignoreCase = true)) {
                encoderBuilder.setVideoEncoderSelector(EncoderSelector { mimeType ->
                    val software = EncoderUtil.getSupportedEncoders(mimeType)
                        .filter { it.isSoftwareOnly }
                    ImmutableList.copyOf(software.ifEmpty {
                        EncoderUtil.getSupportedEncoders(mimeType)
                    })
                })
            }
            val factory = encoderBuilder.build()
            builder.setEncoderFactory(object : Codec.EncoderFactory by factory {
                override fun videoNeedsEncoding(): Boolean = true
            })
        }
        transformer = builder
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    if (token.get()) return
                    // Return the final encoder's actual alignment, in display
                    // orientation. A passthrough/unknown encoder stays strict.
                    outputWidthAlignment = 1; outputHeightAlignment = 1
                    try {
                        val codec = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
                            .firstOrNull { it.name == exportResult.videoEncoderName }
                        val caps = codec?.getCapabilitiesForType(MimeTypes.VIDEO_H264)?.videoCapabilities
                        if (caps != null) {
                            val rotated = portraitOutput && exportResult.width > exportResult.height
                            outputWidthAlignment = if (rotated) caps.heightAlignment else caps.widthAlignment
                            outputHeightAlignment = if (rotated) caps.widthAlignment else caps.heightAlignment
                        }
                    } catch (_: Exception) { /* Unknown capabilities: exact dimensions only. */ }
                    main.removeCallbacks(progressTick); transformer = null
                    overlayBitmap?.recycle(); overlayBitmap = null
                    if (!token.get()) completed()
                }
                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                    if (!token.get()) finish(exportException.message ?: "Render gagal.")
                }
            }).build()
        transformer!!.start(composition, output)
        main.post(progressTick)
    }

    private val progressTick = object : Runnable {
        override fun run() {
            val active = transformer ?: return
            val holder = ProgressHolder()
            if (active.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                sink?.success(mapOf("jobId" to jobId, "progress" to progressBase + progressScale * holder.progress / 100.0))
            }
            main.postDelayed(this, 250)
        }
    }

    private fun finish(error: String?) {
        cancelled.set(true)
        main.removeCallbacks(progressTick)
        val result = pending
        pending = null
        transformer = null
        jobId = null
        val cleanup = temporary
        temporary = emptyList()
        worker.execute {
            overlayBitmap?.recycle(); overlayBitmap = null
            cleanup.forEach { it.delete() }
        }
        if (error == null) result?.success(mapOf(
            "widthAlignment" to outputWidthAlignment,
            "heightAlignment" to outputHeightAlignment))
        else result?.error("RENDER_FAILED", error, null)
    }

    // MediaMetadataRetriever can report the expected duration even when an AVC
    // encoder has written blank samples. Check each final video sample before
    // the Dart queue can mark a job ready or enqueue it for upload.
    private fun verifyExport(path: String, token: AtomicBoolean) {
        worker.execute {
            val error = try {
                val extractor = MediaExtractor()
                try {
                    extractor.setDataSource(path)
                    val videoTrack = (0 until extractor.trackCount).firstOrNull { index ->
                        extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true
                    } ?: error("Video hasil render tidak memiliki track gambar.")
                    extractor.selectTrack(videoTrack)
                    val sample = ByteBuffer.allocateDirect(16 * 1024 * 1024)
                    var frames = 0
                    while (extractor.sampleTrackIndex >= 0) {
                        if (token.get()) error("Render dibatalkan.")
                        sample.clear()
                        val size = extractor.readSampleData(sample, 0)
                        if (size < 0) break
                        if (size > 16) {
                            // Ignore the NAL length/start code and header.
                            var hasPayload = false
                            for (index in 8 until size) {
                                if (sample.get(index).toInt() != 0) { hasPayload = true; break }
                            }
                            check(hasPayload) { "Encoder menghasilkan frame video kosong pada ${extractor.sampleTime / 1000} ms." }
                        }
                        frames++
                        extractor.advance()
                    }
                    check(frames > 0) { "Video hasil render tidak memiliki frame." }
                    null
                } finally { extractor.release() }
            } catch (e: Exception) { e.message ?: "Pemeriksaan video hasil render gagal." }
            main.post { if (!token.get()) finish(error) }
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun compose(source: String, recipe: Map<String, Any?>, reverse: String? = null): Composition {
        val segments = recipe["segments"] as List<Map<String, Number>>
        require(segments.isNotEmpty() && segments.size <= 8) { "Jumlah segmen tidak valid." }
        val keepAudio = recipe["keepCameraAudio"] == true
        val fps = (recipe["fps"] as Number).toInt()
        val width = (recipe["width"] as Number).toInt()
        val height = (recipe["height"] as Number).toInt()
        var sourceAt = (recipe["trimStartMs"] as Number).toLong()
        var durationUs = 0L
        var video = segments.map { segment ->
            val duration = segment["sourceMs"]!!.toLong()
            val speed = segment["speed"]!!.toFloat()
            require(duration in 250..30000 && speed.isFinite() && speed in .25f..4f) { "Segmen tidak valid." }
            val item = clipped(source, sourceAt, sourceAt + duration)
            sourceAt += duration
            durationUs += (duration * 1000.0 / speed).roundToLong()
            EditedMediaItem.Builder(item).setRemoveAudio(!keepAudio).setFrameRate(fps)
                .setSpeed(object : SpeedProvider {
                    override fun getSpeed(timeUs: Long): Float = speed
                    override fun getNextSpeedChangeTimeUs(timeUs: Long): Long = C.TIME_UNSET
                }).build()
        }
        if (reverse != null) {
            val forwardMs = (durationUs / 1000.0).roundToLong()
            video = listOf(EditedMediaItem.Builder(clipped(reverse, 0, forwardMs * 2)).setRemoveAudio(true).build())
            durationUs *= 2
        }
        val sequences = mutableListOf(if (keepAudio && reverse == null) EditedMediaItemSequence.withAudioAndVideoFrom(video) else EditedMediaItemSequence.withVideoFrom(video))
        if (keepAudio && reverse != null) {
            sequences += EditedMediaItemSequence.withAudioFrom(listOf(
                EditedMediaItem.Builder(clipped(source, 0, (durationUs / 2000.0).roundToLong())).setRemoveVideo(true).build()))
        }
        val music = recipe["musicPath"] as String?
        if (music != null) {
            val musicDuration = (probe(music)["durationMs"] as Long)
            val start = (recipe["musicStartMs"] as Number).toLong()
            require(start >= 0 && start < musicDuration) { "Titik awal musik melewati akhir lagu." }
            val available = musicDuration - start
            val totalMs = (durationUs / 1000.0).roundToLong()
            require(recipe["loopMusic"] == true || available >= totalMs) { "Lagu terlalu pendek; aktifkan ulang musik." }
            val audioItems = mutableListOf<EditedMediaItem>()
            var cursor = 0L
            while (cursor < totalMs) {
                val length = min(available, totalMs - cursor)
                val processor = GainEnvelope((recipe["musicVolume"] as Number).toFloat(), cursor,
                    totalMs, min((recipe["fadeMs"] as Number).toLong(), totalMs / 2))
                audioItems += EditedMediaItem.Builder(clipped(music, start, start + length)).setRemoveVideo(true)
                    .setEffects(Effects(listOf(processor), emptyList())).build()
                cursor += length
            }
            sequences += EditedMediaItemSequence.withAudioFrom(audioItems)
        }
        val effects = mutableListOf<Effect>(Presentation.createForWidthAndHeight(width, height, Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP))
        if (reverse == null) {
            val strength = ((recipe["filterStrength"] as? Number)?.toFloat() ?: .7f).coerceIn(0f, 1f)
            when (recipe["filter"] as? String ?: "original") {
                "warm" -> effects += RgbAdjustment.Builder().setRedScale(1 + .15f * strength).setBlueScale(1 - .15f * strength).build()
                "cool" -> effects += RgbAdjustment.Builder().setRedScale(1 - .12f * strength).setBlueScale(1 + .15f * strength).build()
                "vivid" -> { effects += HslAdjustment.Builder().adjustSaturation(25 * strength).build(); effects += Contrast(.12f * strength) }
                "mono" -> effects += HslAdjustment.Builder().adjustSaturation(-100 * strength).build()
                "original" -> Unit
                else -> error("Filter tidak dikenal.")
            }
        }
        val frame = recipe["framePath"] as String?
        if (frame != null && reverse == null) {
            val decoded = BitmapFactory.decodeFile(frame) ?: error("PNG frame tidak dapat dibaca.")
            val bitmap = Bitmap.createScaledBitmap(decoded, width, height, true)
            if (decoded !== bitmap) decoded.recycle()
            overlayBitmap = bitmap
            effects += OverlayEffect(listOf(BitmapOverlay.createStaticBitmapOverlay(bitmap)))
        }
        return Composition.Builder(sequences).setEffects(Effects(emptyList(), effects))
            .setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL).build()
    }

    private fun clipped(path: String, startMs: Long, endMs: Long): MediaItem = MediaItem.Builder()
        .setUri(Uri.fromFile(File(path)))
        .setClippingConfiguration(MediaItem.ClippingConfiguration.Builder().setStartPositionMs(startMs).setEndPositionMs(endMs).build())
        .build()

    // AAC encoders can emit trailing packets past the composition end. Keep the
    // packet spanning the boundary, but omit packets that start after it.
    private fun boundedMuxer(durationUs: Long): Muxer.Factory {
        val factory = FrameworkMuxer.Factory().setVideoDurationUs(durationUs)
        return object : Muxer.Factory by factory {
            override fun create(path: String): Muxer {
                val muxer = factory.create(path)
                val audioTracks = mutableSetOf<Int>()
                return object : Muxer by muxer {
                    override fun addTrack(format: Format): Int {
                        val id = muxer.addTrack(format)
                        if (MimeTypes.isAudio(format.sampleMimeType)) audioTracks.add(id)
                        return id
                    }
                    override fun writeSampleData(trackId: Int, byteBuffer: ByteBuffer, bufferInfo: BufferInfo) {
                        if (trackId in audioTracks && bufferInfo.presentationTimeUs >= durationUs) return
                        muxer.writeSampleData(trackId, byteBuffer, bufferInfo)
                    }
                }
            }
        }
    }

    private fun probe(path: String): Map<String, Any> {
        val reader = MediaMetadataRetriever()
        try {
            reader.setDataSource(path)
            val duration = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: error("Durasi media tidak ditemukan.")
            var width = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            var height = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val rotation = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            if (rotation == 90 || rotation == 270) { val old = width; width = height; height = old }
            var frameRate = 0.0
            val extractor = MediaExtractor()
            try {
                extractor.setDataSource(path)
                for (i in 0 until extractor.trackCount) {
                    val format = extractor.getTrackFormat(i)
                    if (format.getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true && format.containsKey(MediaFormat.KEY_FRAME_RATE)) {
                        frameRate = try { format.getInteger(MediaFormat.KEY_FRAME_RATE).toDouble() } catch (_: Exception) { format.getFloat(MediaFormat.KEY_FRAME_RATE).toDouble() }
                    }
                }
            } finally { extractor.release() }
            return mapOf("durationMs" to duration, "width" to width, "height" to height, "frameRate" to frameRate)
        } finally { reader.release() }
    }

    fun dispose() {
        cancelled.set(true)
        transformer?.cancel()
        finish("Aplikasi menutup renderer.")
        worker.shutdown()
        sink = null
    }
}

@UnstableApi
private class GainEnvelope(private val volume: Float, private val offsetMs: Long, private val totalMs: Long,
    private val fadeMs: Long) : BaseAudioProcessor() {
    private var sampleIndex = 0L
    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT && inputAudioFormat.encoding != C.ENCODING_PCM_FLOAT) {
            throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        }
        return inputAudioFormat
    }
    override fun onFlush() { sampleIndex = 0 }
    override fun queueInput(inputBuffer: ByteBuffer) {
        inputBuffer.order(ByteOrder.nativeOrder())
        val output = replaceOutputBuffer(inputBuffer.remaining()).order(ByteOrder.nativeOrder())
        while (inputBuffer.hasRemaining()) {
            val timeMs = offsetMs + (sampleIndex / inputAudioFormat.channelCount) * 1000.0 / inputAudioFormat.sampleRate
            var gain = volume.toDouble()
            if (fadeMs > 0) gain *= min(1.0, min(timeMs / fadeMs, (totalMs - timeMs) / fadeMs)).coerceAtLeast(0.0)
            if (inputAudioFormat.encoding == C.ENCODING_PCM_FLOAT) output.putFloat((inputBuffer.float * gain).toFloat().coerceIn(-1f, 1f))
            else output.putShort((inputBuffer.short * gain).toInt().coerceIn(-32768, 32767).toShort())
            sampleIndex++
        }
        output.flip()
    }
}
