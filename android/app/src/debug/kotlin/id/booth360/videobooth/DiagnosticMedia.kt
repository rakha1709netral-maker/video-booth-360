package id.booth360.videobooth

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.RandomAccessFile

/** Debug-only, synthetic media. Never reads camera, gallery, or account data. */
@UnstableApi
object DiagnosticMedia {
    private var active: Transformer? = null
    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "id.booth360/diagnostic_media").setMethodCallHandler { call, result ->
            if (call.method != "generateUploadFixture") { result.notImplemented(); return@setMethodCallHandler }
            if (active != null) { result.error("BUSY", "Fixture sedang dibuat", null); return@setMethodCallHandler }
            try {
                val folder = File(context.cacheDir, "synthetic-upload-test").apply { mkdirs() }
                val png = File(folder, "test.png")
                val output = File(folder, "synthetic-test-upload.mp4")
                if (output.exists()) output.delete()
                val bitmap = Bitmap.createBitmap(720, 1280, Bitmap.Config.ARGB_8888)
                Canvas(bitmap).apply {
                    drawColor(Color.rgb(16, 23, 24))
                    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(201, 248, 106); textSize = 70f; textAlign = Paint.Align.CENTER }
                    drawText("TEST UPLOAD", 360f, 580f, paint)
                    paint.textSize = 30f
                    drawText("VIDEO SINTETIS", 360f, 660f, paint)
                    drawText("Tidak berisi rekaman kamera", 360f, 720f, paint)
                }
                png.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
                bitmap.recycle()
                val item = EditedMediaItem.Builder(MediaItem.Builder().setUri(png.toURI().toString()).setImageDurationMs(3000).build())
                    .setFrameRate(30).setRemoveAudio(true).build()
                active = Transformer.Builder(context).setVideoMimeType(MimeTypes.VIDEO_H264)
                    .addListener(object : Transformer.Listener {
                        override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                            try {
                                // A valid MP4 free-space atom makes this fixture span multiple
                                // upload chunks, without embedding personal or third-party media.
                                RandomAccessFile(output, "rw").use {
                                    it.seek(it.length())
                                    it.writeInt(5 * 1024 * 1024 + 8)
                                    it.writeBytes("free")
                                    it.write(ByteArray(5 * 1024 * 1024))
                                }
                                result.success(output.absolutePath)
                            } catch (e: Exception) { result.error("FIXTURE_FAILED", e.message, null) }
                            active = null
                        }
                        override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                            active = null
                            result.error("FIXTURE_FAILED", exportException.message, null)
                        }
                    }).build()
                active!!.start(item, output.absolutePath)
            } catch (e: Exception) { active = null; result.error("FIXTURE_FAILED", e.message, null) }
        }
    }
}
