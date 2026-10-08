package id.booth360.videobooth

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.ceil

/** Build forward + reverse from independently decodable AVC samples.
 * Forward export must be all-intra. Avoid backwards decoder seeks that returned
 * stale pictures on the Redmi's longer variable-frame-rate clips.
 */
internal object ReverseEncoder {
    fun encode(source: String, output: String, durationUs: Long, fps: Int,
               cancelled: AtomicBoolean, progress: (Double) -> Unit) {
        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        var started = false
        try {
            extractor.setDataSource(source)
            val videoTrack = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true
            } ?: error("Track video tidak ditemukan.")
            extractor.selectTrack(videoTrack)
            val format = extractor.getTrackFormat(videoTrack)
            format.setLong(MediaFormat.KEY_DURATION, durationUs * 2)
            format.setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            val times = mutableListOf<Long>()
            while (extractor.sampleTime >= 0 && extractor.sampleTime < durationUs) {
                check(!cancelled.get()) { "Render dibatalkan." }
                check(extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) {
                    "Encoder HP tidak menghasilkan frame mandiri untuk boomerang. Nonaktifkan boomerang pada perangkat ini."
                }
                val time = extractor.sampleTime
                check(times.isEmpty() || time > times.last()) { "Urutan waktu frame tidak valid." }
                times += time
                extractor.advance()
            }
            check(times.isNotEmpty() && times.first() == 0L) { "Awal video reverse tidak valid." }
            val reader = MediaMetadataRetriever()
            val rotation = try {
                reader.setDataSource(source)
                reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            } finally { reader.release() }
            val writer = MediaMuxer(output, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            muxer = writer
            writer.setOrientationHint(rotation)
            val track = writer.addTrack(format)
            writer.start(); started = true
            // One compressed picture, never an entire clip of decoded bitmaps.
            val capacity = maxOf(
                if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE) else 0,
                format.getInteger(MediaFormat.KEY_WIDTH) * format.getInteger(MediaFormat.KEY_HEIGHT) * 3 / 2 + 65536)
            val buffer = ByteBuffer.allocateDirect(capacity)
            val info = MediaCodec.BufferInfo()
            // One continuous video track avoids a decoder/clock reset at the
            // turn-around point when Media3 switches between VFR/CFR inputs.
            extractor.seekTo(0, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
            for (time in times) {
                check(!cancelled.get()) { "Render dibatalkan." }
                check(extractor.sampleTime == time)
                buffer.clear()
                val bytes = extractor.readSampleData(buffer, 0)
                check(bytes > 0)
                info.set(0, bytes, time, MediaCodec.BUFFER_FLAG_KEY_FRAME)
                writer.writeSampleData(track, buffer, info)
                extractor.advance()
            }
            val frames = ceil(durationUs * fps / 1_000_000.0).toInt()
            var index = times.lastIndex
            var loadedIndex = -1
            var size = 0
            for (frame in 0 until frames) {
                check(!cancelled.get()) { "Render dibatalkan." }
                val target = (durationUs - (frame + 1L) * 1_000_000L / fps).coerceAtLeast(0)
                while (index > 0 && times[index] > target) index--
                if (loadedIndex != index) {
                    extractor.seekTo(times[index], MediaExtractor.SEEK_TO_CLOSEST_SYNC)
                    check(extractor.sampleTime == times[index]) { "Frame reverse tidak tepat; proses dihentikan agar hasil tidak freeze." }
                    buffer.clear()
                    size = extractor.readSampleData(buffer, 0)
                    check(size > 0) { "Frame reverse kosong." }
                    loadedIndex = index
                }
                info.set(0, size, durationUs + frame * 1_000_000L / fps, MediaCodec.BUFFER_FLAG_KEY_FRAME)
                writer.writeSampleData(track, buffer, info)
                progress((frame + 1.0) / frames)
            }
            info.set(0, 0, durationUs * 2, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            writer.writeSampleData(track, ByteBuffer.allocate(0), info)
            writer.stop(); started = false
        } finally {
            if (started) runCatching { muxer?.stop() }
            muxer?.release()
            extractor.release()
        }
    }
}
