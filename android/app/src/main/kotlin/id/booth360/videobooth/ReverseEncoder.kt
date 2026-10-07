package id.booth360.videobooth

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLExt
import android.opengl.GLES20
import android.opengl.GLUtils
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.ceil

/** Reverses the already edited picture, keeping only one decoded frame in RAM. */
internal object ReverseEncoder {
    fun encode(source: String, output: String, width: Int, height: Int, fps: Int,
               durationUs: Long, cancelled: AtomicBoolean, progress: (Double) -> Unit) {
        val reader = MediaMetadataRetriever()
        val codec = MediaCodec.createEncoderByType("video/avc")
        val muxer = MediaMuxer(output, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var started = false
        var codecStarted = false
        var track = -1
        var surface: android.view.Surface? = null
        val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        var eglContext = EGL14.EGL_NO_CONTEXT
        var eglSurface = EGL14.EGL_NO_SURFACE
        try {
            reader.setDataSource(source)
            val format = MediaFormat.createVideoFormat("video/avc", width, height).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, if (width >= 2160) 32_000_000 else if (width >= 1080) 16_000_000 else 8_000_000)
                setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            }
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            surface = codec.createInputSurface()
            check(EGL14.eglInitialize(display, IntArray(2), 0, IntArray(2), 0))
            val configs = arrayOfNulls<android.opengl.EGLConfig>(1)
            check(EGL14.eglChooseConfig(display, intArrayOf(EGL14.EGL_RED_SIZE,8,EGL14.EGL_GREEN_SIZE,8,
                EGL14.EGL_BLUE_SIZE,8,EGL14.EGL_RENDERABLE_TYPE,EGL14.EGL_OPENGL_ES2_BIT,
                0x3142,1,EGL14.EGL_NONE),0,configs,0,1,IntArray(1),0))
            eglContext = EGL14.eglCreateContext(display,configs[0],EGL14.EGL_NO_CONTEXT,
                intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION,2,EGL14.EGL_NONE),0)
            eglSurface = EGL14.eglCreateWindowSurface(display,configs[0],surface,intArrayOf(EGL14.EGL_NONE),0)
            check(EGL14.eglMakeCurrent(display,eglSurface,eglSurface,eglContext))
            fun shader(type: Int, code: String): Int {
                val id = GLES20.glCreateShader(type)
                GLES20.glShaderSource(id, code); GLES20.glCompileShader(id)
                val status = IntArray(1); GLES20.glGetShaderiv(id,GLES20.GL_COMPILE_STATUS,status,0)
                check(status[0] != 0) { GLES20.glGetShaderInfoLog(id) }
                return id
            }
            val vertex = shader(GLES20.GL_VERTEX_SHADER,"attribute vec2 p; attribute vec2 uv; varying vec2 v; void main(){gl_Position=vec4(p,0.,1.);v=uv;}")
            val fragment = shader(GLES20.GL_FRAGMENT_SHADER,"precision mediump float; varying vec2 v; uniform sampler2D tex; void main(){gl_FragColor=texture2D(tex,v);}")
            val program = GLES20.glCreateProgram()
            GLES20.glAttachShader(program,vertex); GLES20.glAttachShader(program,fragment); GLES20.glLinkProgram(program)
            GLES20.glUseProgram(program)
            val vertices = ByteBuffer.allocateDirect(16 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
            vertices.put(floatArrayOf(-1f,-1f,0f,1f, 1f,-1f,1f,1f, -1f,1f,0f,0f, 1f,1f,1f,0f)).position(0)
            val p = GLES20.glGetAttribLocation(program,"p")
            GLES20.glVertexAttribPointer(p,2,GLES20.GL_FLOAT,false,16,vertices); GLES20.glEnableVertexAttribArray(p)
            vertices.position(2)
            val uv = GLES20.glGetAttribLocation(program,"uv")
            GLES20.glVertexAttribPointer(uv,2,GLES20.GL_FLOAT,false,16,vertices); GLES20.glEnableVertexAttribArray(uv)
            val textures = IntArray(1); GLES20.glGenTextures(1,textures,0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D,textures[0])
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D,GLES20.GL_TEXTURE_MIN_FILTER,GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D,GLES20.GL_TEXTURE_MAG_FILTER,GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D,GLES20.GL_TEXTURE_WRAP_S,GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D,GLES20.GL_TEXTURE_WRAP_T,GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glViewport(0,0,width,height)
            codec.start(); codecStarted = true
            val info = MediaCodec.BufferInfo()
            fun drain(end: Boolean) {
                val deadline = System.nanoTime() + 30_000_000_000L
                while (true) {
                    check(!cancelled.get()) { "Render dibatalkan." }
                    val index = codec.dequeueOutputBuffer(info, if (end) 10_000 else 0)
                    if (index == MediaCodec.INFO_TRY_AGAIN_LATER) {
                        if (!end) return
                        check(System.nanoTime() < deadline) { "Encoder reverse tidak merespons." }
                    } else if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        check(!started)
                        track = muxer.addTrack(codec.outputFormat); muxer.start(); started = true
                    } else if (index >= 0) {
                        val buffer = codec.getOutputBuffer(index)!!
                        if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) info.size = 0
                        if (info.size > 0) {
                            check(started)
                            buffer.position(info.offset); buffer.limit(info.offset + info.size)
                            muxer.writeSampleData(track,buffer,info)
                        }
                        val done = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                        codec.releaseOutputBuffer(index,false)
                        if (done) return
                    }
                }
            }
            val frames = ceil(durationUs * fps / 1_000_000.0).toInt()
            for (i in 0 until frames) {
                check(!cancelled.get()) { "Render dibatalkan." }
                drain(false)
                val timeUs = (durationUs - (i + 1L) * 1_000_000L / fps).coerceAtLeast(0)
                val bitmap = (if (android.os.Build.VERSION.SDK_INT >= 27)
                    reader.getScaledFrameAtTime(timeUs,MediaMetadataRetriever.OPTION_CLOSEST,width,height)
                    else reader.getFrameAtTime(timeUs,MediaMetadataRetriever.OPTION_CLOSEST))
                    ?: error("Frame reverse tidak dapat dibaca.")
                try { GLUtils.texImage2D(GLES20.GL_TEXTURE_2D,0,bitmap,0) } finally { bitmap.recycle() }
                GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP,0,4)
                EGLExt.eglPresentationTimeANDROID(display,eglSurface,i * 1_000_000_000L / fps)
                check(EGL14.eglSwapBuffers(display,eglSurface)) { "Gagal menulis frame reverse." }
                drain(false)
                progress((i + 1.0) / frames)
            }
            codec.signalEndOfInputStream(); drain(true)
            GLES20.glDeleteTextures(1,textures,0); GLES20.glDeleteProgram(program)
            GLES20.glDeleteShader(vertex); GLES20.glDeleteShader(fragment)
        } finally {
            if (codecStarted) runCatching { codec.stop() }
            codec.release()
            if (started) runCatching { muxer.stop() }
            muxer.release(); reader.release()
            EGL14.eglMakeCurrent(display,EGL14.EGL_NO_SURFACE,EGL14.EGL_NO_SURFACE,EGL14.EGL_NO_CONTEXT)
            if (eglSurface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display,eglSurface)
            if (eglContext != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display,eglContext)
            EGL14.eglReleaseThread(); EGL14.eglTerminate(display)
            surface?.release()
        }
    }
}
