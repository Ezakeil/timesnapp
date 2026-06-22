package com.example.anti_fraud_timestamp_camera

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES20
import android.opengl.EGLExt
import android.util.Log
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.LinkedBlockingQueue

object NativeVideoRecorder {
    private const val TAG = "NativeVideoRecorder"

    data class Config(val outputPath: String, val width: Int, val height: Int, val fps: Int, val recordingStartUtcMs: Long?)

    private var recordingThread: Thread? = null
    @Volatile private var isRecording = false
    private var currentConfig: Config? = null
    private val cameraQueue = LinkedBlockingQueue<ByteArray>(30)
    @Volatile private var latestOverlay: ByteArray? = null

    fun startRecording(args: Map<String, Any?>): Boolean {
        Log.i(TAG, "startRecording called with: $args")
        val output = args["outputPath"] as? String ?: return false
        val width = (args["width"] as? Int) ?: 1280
        val height = (args["height"] as? Int) ?: 720
        val fps = (args["fps"] as? Int) ?: 30
        val startMs = (args["recordingStartUtcMs"] as? Number)?.toLong()

        currentConfig = Config(output, width, height, fps, startMs)
        cameraQueue.clear()
        latestOverlay = null
        isRecording = true

        recordingThread = Thread {
            try {
                runEncodingLoop(output, width, height, fps, startMs)
            } catch (ex: Exception) {
                Log.e(TAG, "Encoding loop failed", ex)
            } finally {
                isRecording = false
            }
        }
        recordingThread?.start()
        return true
    }

    fun pushCameraFrame(bytes: ByteArray): Boolean {
        if (!isRecording) return false
        return cameraQueue.offer(bytes)
    }

    fun pushOverlayFrame(bytes: ByteArray): Boolean {
        if (!isRecording) return false
        latestOverlay = bytes
        return true
    }

    fun stopRecording(): String? {
        Log.i(TAG, "stopRecording called")
        isRecording = false
        try {
            recordingThread?.join(5000)
        } catch (e: InterruptedException) {
            Log.w(TAG, "Interrupted while waiting for recording thread", e)
        }
        val out = currentConfig?.outputPath
        currentConfig = null
        cameraQueue.clear()
        latestOverlay = null
        return out
    }

    private fun runEncodingLoop(outputPath: String, width: Int, height: Int, fps: Int, recordingStartUtcMs: Long?) {
        val mime = "video/avc"
        val bitrate = (width * height * fps * 0.07).toInt().coerceAtLeast(1_200_000)

        val format = MediaFormat.createVideoFormat(mime, width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }

        val encoder = MediaCodec.createEncoderByType(mime)
        encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val inputSurface = encoder.createInputSurface()
        encoder.start()

        val muxerFile = File(outputPath)
        if (muxerFile.exists()) muxerFile.delete()
        val muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

        val egl = EglHelper()
        egl.init(inputSurface)

        var trackIndex = -1
        var muxerStarted = false
        val bufferInfo = MediaCodec.BufferInfo()

        val startNano = recordingStartUtcMs?.times(1_000_000L) ?: System.nanoTime()
        var frameCount = 0L

        try {
            while (isRecording || cameraQueue.isNotEmpty()) {
                val frame = cameraQueue.poll()
                if (frame == null) {
                    Thread.sleep(5)
                    continue
                }

                egl.makeCurrent()
                val overlay = latestOverlay
                egl.drawCameraAndOverlay(frame, overlay, width, height)

                val pts = startNano + frameCount * 1_000_000_000L / fps
                egl.setPresentationTime(pts)
                egl.swapBuffers()
                frameCount++

                while (true) {
                    val outputIndex = encoder.dequeueOutputBuffer(bufferInfo, 0)
                    if (outputIndex == MediaCodec.INFO_TRY_AGAIN_LATER) break
                    if (outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val newFormat = encoder.outputFormat
                        trackIndex = muxer.addTrack(newFormat)
                        muxer.start()
                        muxerStarted = true
                    } else if (outputIndex >= 0) {
                        val encodedData = encoder.getOutputBuffer(outputIndex)
                        if (bufferInfo.size > 0 && muxerStarted && encodedData != null) {
                            encodedData.position(bufferInfo.offset)
                            encodedData.limit(bufferInfo.offset + bufferInfo.size)
                            muxer.writeSampleData(trackIndex, encodedData, bufferInfo)
                        }
                        encoder.releaseOutputBuffer(outputIndex, false)
                    }
                }
            }

            encoder.signalEndOfInputStream()
            var draining = true
            while (draining) {
                val outputIndex = encoder.dequeueOutputBuffer(bufferInfo, 1000)
                if (outputIndex == MediaCodec.INFO_TRY_AGAIN_LATER) continue
                if (outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val newFormat = encoder.outputFormat
                    trackIndex = muxer.addTrack(newFormat)
                    muxer.start()
                    muxerStarted = true
                    continue
                }
                if (outputIndex >= 0) {
                    val encodedData = encoder.getOutputBuffer(outputIndex)
                    if (bufferInfo.size > 0 && muxerStarted && encodedData != null) {
                        encodedData.position(bufferInfo.offset)
                        encodedData.limit(bufferInfo.offset + bufferInfo.size)
                        muxer.writeSampleData(trackIndex, encodedData, bufferInfo)
                    }
                    encoder.releaseOutputBuffer(outputIndex, false)
                    if (bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                        draining = false
                    }
                }
            }
        } finally {
            try { encoder.stop() } catch (_: Exception) {}
            try { encoder.release() } catch (_: Exception) {}
            try { if (muxerStarted) muxer.stop() } catch (_: Exception) {}
            try { muxer.release() } catch (_: Exception) {}
            try { egl.release() } catch (_: Exception) {}
        }
    }

    private class EglHelper {
        private var eglDisplay: EGLDisplay? = null
        private var eglContext: EGLContext? = null
        private var eglSurface: EGLSurface? = null

        private var cameraTexture = 0
        private var program = 0
        private var positionHandle = 0
        private var texCoordHandle = 0
        private var textureHandle = 0
        private var textureUnitHandle = 0

        fun init(surface: android.view.Surface) {
            eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            val version = IntArray(2)
            EGL14.eglInitialize(eglDisplay, version, 0, version, 1)

            val attribList = intArrayOf(
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL14.EGL_NONE
            )
            val configs = arrayOfNulls<EGLConfig>(1)
            val numConfigs = IntArray(1)
            EGL14.eglChooseConfig(eglDisplay, attribList, 0, configs, 0, configs.size, numConfigs, 0)
            val eglConfig = configs[0]

            val attribListCtx = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE)
            eglContext = EGL14.eglCreateContext(eglDisplay, eglConfig, EGL14.EGL_NO_CONTEXT, attribListCtx, 0)

            val surfaceAttribs = intArrayOf(EGL14.EGL_NONE)
            eglSurface = EGL14.eglCreateWindowSurface(eglDisplay, eglConfig, surface, surfaceAttribs, 0)

            EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)

            cameraTexture = createTexture()
            program = createProgram(VERTEX_SHADER, FRAGMENT_SHADER)
            positionHandle = GLES20.glGetAttribLocation(program, "aPosition")
            texCoordHandle = GLES20.glGetAttribLocation(program, "aTexCoord")
            textureHandle = GLES20.glGetUniformLocation(program, "uTexture")
            textureUnitHandle = GLES20.glGetUniformLocation(program, "uTextureUnit")
        }

        fun makeCurrent() {
            EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)
        }

        fun drawCameraAndOverlay(cameraBytes: ByteArray, overlayBytes: ByteArray?, width: Int, height: Int) {
            GLES20.glViewport(0, 0, width, height)
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
            GLES20.glUseProgram(program)

            GLES20.glEnableVertexAttribArray(positionHandle)
            GLES20.glEnableVertexAttribArray(texCoordHandle)

            val vertices = floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)
            val texCoords = floatArrayOf(0f, 1f, 1f, 1f, 0f, 0f, 1f, 0f)
            val vb = ByteBuffer.allocateDirect(vertices.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
            vb.put(vertices).position(0)
            val tb = ByteBuffer.allocateDirect(texCoords.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
            tb.put(texCoords).position(0)

            GLES20.glVertexAttribPointer(positionHandle, 2, GLES20.GL_FLOAT, false, 0, vb)
            GLES20.glVertexAttribPointer(texCoordHandle, 2, GLES20.GL_FLOAT, false, 0, tb)

            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, cameraTexture)
            val cameraBuffer = ByteBuffer.allocateDirect(cameraBytes.size).order(ByteOrder.nativeOrder())
            cameraBuffer.put(cameraBytes).position(0)
            GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, width, height, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, cameraBuffer)
            GLES20.glUniform1i(textureHandle, 0)
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)

            if (overlayBytes != null) {
                val overlayTex = createTexture()
                GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, overlayTex)
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_NEAREST)
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_NEAREST)
                val overlayBuffer = ByteBuffer.allocateDirect(overlayBytes.size).order(ByteOrder.nativeOrder())
                overlayBuffer.put(overlayBytes).position(0)
                GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, width, height, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, overlayBuffer)
                GLES20.glEnable(GLES20.GL_BLEND)
                GLES20.glBlendFunc(GLES20.GL_ONE, GLES20.GL_ONE_MINUS_SRC_ALPHA)
                GLES20.glUniform1i(textureHandle, 0)
                GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
                GLES20.glDisable(GLES20.GL_BLEND)
                GLES20.glDeleteTextures(1, intArrayOf(overlayTex), 0)
            }

            GLES20.glDisableVertexAttribArray(positionHandle)
            GLES20.glDisableVertexAttribArray(texCoordHandle)
        }

        fun setPresentationTime(nanos: Long) {
            eglDisplay?.let { display ->
                eglSurface?.let { surface ->
                    try {
                        EGLExt.eglPresentationTimeANDROID(display, surface, nanos)
                    } catch (_: Exception) {
                    }
                }
            }
        }

        fun swapBuffers() {
            EGL14.eglSwapBuffers(eglDisplay, eglSurface)
        }

        fun release() {
            try { EGL14.eglMakeCurrent(eglDisplay, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT) } catch (_: Exception) {}
            try { eglSurface?.let { EGL14.eglDestroySurface(eglDisplay, it) } } catch (_: Exception) {}
            try { eglContext?.let { EGL14.eglDestroyContext(eglDisplay, it) } } catch (_: Exception) {}
            try { eglDisplay?.let { EGL14.eglTerminate(it) } } catch (_: Exception) {}
        }

        private fun createTexture(): Int {
            val tex = IntArray(1)
            GLES20.glGenTextures(1, tex, 0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, tex[0])
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_NEAREST)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_NEAREST)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
            return tex[0]
        }

        private fun loadShader(type: Int, shaderCode: String): Int {
            val shader = GLES20.glCreateShader(type)
            GLES20.glShaderSource(shader, shaderCode)
            GLES20.glCompileShader(shader)
            return shader
        }

        private fun createProgram(vs: String, fs: String): Int {
            val vertexShader = loadShader(GLES20.GL_VERTEX_SHADER, vs)
            val fragmentShader = loadShader(GLES20.GL_FRAGMENT_SHADER, fs)
            val program = GLES20.glCreateProgram()
            GLES20.glAttachShader(program, vertexShader)
            GLES20.glAttachShader(program, fragmentShader)
            GLES20.glLinkProgram(program)
            return program
        }

        companion object {
            private const val VERTEX_SHADER = "attribute vec4 aPosition; attribute vec2 aTexCoord; varying vec2 vTexCoord; void main() { vTexCoord = aTexCoord; gl_Position = aPosition; }"
            private const val FRAGMENT_SHADER = "precision mediump float; varying vec2 vTexCoord; uniform sampler2D uTexture; void main() { gl_FragColor = texture2D(uTexture, vTexCoord); }"
        }
    }
}
