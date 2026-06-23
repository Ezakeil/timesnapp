package com.example.anti_fraud_timestamp_camera

import android.graphics.*
import android.media.*
import android.util.Log
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.*

/**
 * Post-processes a recorded video to burn timestamp overlay on every frame.
 * Decode → overlay (Canvas) → re-encode via Surface → mux with original audio.
 */
object NativeVideoPostProcessor {
    private const val TAG = "VideoPostProc"

    fun process(
        inputPath: String, outputPath: String,
        startTimeMs: Long,
        use24h: Boolean, ddMm: Boolean,
        address: String, isOnline: Boolean,
        fontWhite: Boolean, contrast: Float
    ): Boolean {
        var extractor: MediaExtractor? = null
        var decoder: MediaCodec? = null
        var encoder: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var encoderSurface: android.view.Surface? = null

        try {
            extractor = MediaExtractor().apply { setDataSource(inputPath) }

            val vidIdx = findTrack(extractor, "video/")
            if (vidIdx < 0) { Log.e(TAG, "No video track"); return false }
            val vidFmt = extractor.getTrackFormat(vidIdx)
            val mime = vidFmt.getString(MediaFormat.KEY_MIME)!!
            val w = vidFmt.getInteger(MediaFormat.KEY_WIDTH)
            val h = vidFmt.getInteger(MediaFormat.KEY_HEIGHT)

            val bitrate = (w * h * 30 * 0.12).toInt().coerceAtLeast(3_000_000)

            // Decoder — output to buffers (not Surface) so we can access pixels
            decoder = MediaCodec.createDecoderByType(mime)
            decoder.configure(vidFmt, null, null, 0)
            decoder.start()

            // Get rotation — we'll physically rotate frames instead of using orientationHint
            val rotation = if (vidFmt.containsKey(MediaFormat.KEY_ROTATION)) {
                vidFmt.getInteger(MediaFormat.KEY_ROTATION)
            } else {
                val retriever = MediaMetadataRetriever()
                try {
                    retriever.setDataSource(inputPath)
                    retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                        ?.toIntOrNull() ?: 0
                } finally { retriever.release() }
            }

            // Output dimensions: if rotation is 90/270, swap w/h for portrait output
            val outW = if (rotation == 90 || rotation == 270) h else w
            val outH = if (rotation == 90 || rotation == 270) w else h

            val encFmt = MediaFormat.createVideoFormat("video/avc", outW, outH).apply {
                setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                setInteger(MediaFormat.KEY_FRAME_RATE, 30)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                setInteger(MediaFormat.KEY_COLOR_FORMAT,
                    MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            }
            encoder = MediaCodec.createEncoderByType("video/avc")
            encoder.configure(encFmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoderSurface = encoder.createInputSurface()
            encoder.start()

            muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            // No setOrientationHint — frames are physically rotated

            // Process video frames
            extractor.selectTrack(vidIdx)
            val outTrackIdx = processFrames(
                extractor, decoder, encoder, encoderSurface, muxer,
                w, h, outW, outH, rotation, startTimeMs, use24h, ddMm, address, isOnline, fontWhite, contrast
            )

            // Copy audio track
            val audIdx = findTrack(extractor, "audio/")
            if (audIdx >= 0) {
                copyAudioTrack(inputPath, muxer)
            }

            return outTrackIdx >= 0
        } catch (e: Exception) {
            Log.e(TAG, "process error", e)
            return false
        } finally {
            try { decoder?.stop(); decoder?.release() } catch (_: Exception) {}
            try { encoder?.stop(); encoder?.release() } catch (_: Exception) {}
            try { encoderSurface?.release() } catch (_: Exception) {}
            try { muxer?.stop(); muxer?.release() } catch (_: Exception) {}
            try { extractor?.release() } catch (_: Exception) {}
        }
    }

    private fun processFrames(
        extractor: MediaExtractor,
        decoder: MediaCodec, encoder: MediaCodec,
        encSurface: android.view.Surface, muxer: MediaMuxer,
        w: Int, h: Int, outW: Int, outH: Int, rotation: Int, startTimeMs: Long,
        use24h: Boolean, ddMm: Boolean, address: String,
        isOnline: Boolean, fontWhite: Boolean, contrast: Float
    ): Int {
        val info = MediaCodec.BufferInfo()
        var inputDone = false
        var outTrack = -1
        var muxerStarted = false

        while (true) {
            // Feed compressed data to decoder
            if (!inputDone) {
                val inIdx = decoder.dequeueInputBuffer(5000)
                if (inIdx >= 0) {
                    val buf = decoder.getInputBuffer(inIdx)!!
                    val size = extractor.readSampleData(buf, 0)
                    if (size < 0) {
                        decoder.queueInputBuffer(inIdx, 0, 0, 0,
                            MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        decoder.queueInputBuffer(inIdx, 0, size, extractor.sampleTime, 0)
                        extractor.advance()
                    }
                }
            }

            // Drain decoder → overlay → push to encoder
            val decOut = decoder.dequeueOutputBuffer(info, 5000)
            if (decOut >= 0) {
                val eos = (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0

                if (info.size > 0) {
                    val image = decoder.getOutputImage(decOut)
                    if (image != null) {
                        var bmp = imageToBitmap(image, w, h)
                        val frameMs = startTimeMs + info.presentationTimeUs / 1000

                        // Physically rotate to portrait if needed
                        if (rotation != 0) {
                            val matrix = android.graphics.Matrix().apply { postRotate(rotation.toFloat()) }
                            val rotated = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true)
                            if (rotated !== bmp) bmp.recycle()
                            bmp = rotated
                        }

                        // Draw overlay on the correctly-oriented frame
                        val oBmp = if (bmp.isMutable) bmp else bmp.copy(Bitmap.Config.ARGB_8888, true)
                        if (oBmp !== bmp) bmp.recycle()
                        val canvas = Canvas(oBmp)
                        drawFrameOverlay(canvas, oBmp.width, oBmp.height, frameMs,
                            use24h, ddMm, address, isOnline, fontWhite, contrast)

                        // Scale to encoder output size and draw
                        val encCanvas = encSurface.lockHardwareCanvas()
                        val dst = RectF(0f, 0f, outW.toFloat(), outH.toFloat())
                        encCanvas.drawBitmap(oBmp, null, dst, null)
                        encSurface.unlockCanvasAndPost(encCanvas)
                        oBmp.recycle()
                    }
                }

                decoder.releaseOutputBuffer(decOut, false)

                // Drain encoder output
                while (true) {
                    val encOut = encoder.dequeueOutputBuffer(info, 0)
                    if (encOut == MediaCodec.INFO_TRY_AGAIN_LATER) break
                    if (encOut == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        outTrack = muxer.addTrack(encoder.outputFormat)
                        muxer.start()
                        muxerStarted = true
                        continue
                    }
                    if (encOut >= 0) {
                        val encBuf = encoder.getOutputBuffer(encOut)
                        if (info.size > 0 && muxerStarted && encBuf != null) {
                            encBuf.position(info.offset)
                            encBuf.limit(info.offset + info.size)
                            muxer.writeSampleData(outTrack, encBuf, info)
                        }
                        encoder.releaseOutputBuffer(encOut, false)
                    }
                }

                if (eos) {
                    encoder.signalEndOfInputStream()
                    // Drain remaining
                    var draining = true
                    while (draining) {
                        val encOut = encoder.dequeueOutputBuffer(info, 5000)
                        if (encOut == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                            if (!muxerStarted) {
                                outTrack = muxer.addTrack(encoder.outputFormat)
                                muxer.start(); muxerStarted = true
                            }
                            continue
                        }
                        if (encOut >= 0) {
                            val encBuf = encoder.getOutputBuffer(encOut)
                            if (info.size > 0 && muxerStarted && encBuf != null) {
                                encBuf.position(info.offset)
                                encBuf.limit(info.offset + info.size)
                                muxer.writeSampleData(outTrack, encBuf, info)
                            }
                            encoder.releaseOutputBuffer(encOut, false)
                            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                                draining = false
                            }
                        }
                    }
                    break
                }
            }
        }
        return outTrack
    }

    private fun copyAudioTrack(inputPath: String, muxer: MediaMuxer) {
        try {
            val ext = MediaExtractor().apply { setDataSource(inputPath) }
            val audIdx = findTrack(ext, "audio/")
            if (audIdx < 0) { ext.release(); return }
            ext.selectTrack(audIdx)
            val fmt = ext.getTrackFormat(audIdx)
            val trackIdx = muxer.addTrack(fmt)
            val buf = ByteBuffer.allocate(1024 * 1024)
            val info = MediaCodec.BufferInfo()
            while (true) {
                val size = ext.readSampleData(buf, 0)
                if (size < 0) break
                info.offset = 0; info.size = size
                info.presentationTimeUs = ext.sampleTime
                info.flags = ext.sampleFlags
                muxer.writeSampleData(trackIdx, buf, info)
                ext.advance()
            }
            ext.release()
        } catch (e: Exception) {
            Log.w(TAG, "Audio copy failed (non-fatal): ${e.message}")
        }
    }

    private fun imageToBitmap(image: Image, w: Int, h: Int): Bitmap {
        val planes = image.planes
        val yBuf = planes[0].buffer
        val uBuf = planes[1].buffer
        val vBuf = planes[2].buffer
        val yStride = planes[0].rowStride
        val uvStride = planes[1].rowStride
        val uvPixel = planes[1].pixelStride

        val nv21 = ByteArray(w * h * 3 / 2)

        // Y plane
        if (yStride == w) {
            val copyLen = minOf(yBuf.remaining(), w * h)
            yBuf.get(nv21, 0, copyLen)
        } else {
            for (row in 0 until h) {
                val srcOff = row * yStride
                if (srcOff + w > yBuf.capacity()) break
                yBuf.position(srcOff)
                yBuf.get(nv21, row * w, minOf(w, yBuf.remaining()))
            }
        }

        // UV interleaved (NV21 = VUVU)
        var pos = w * h
        for (row in 0 until h / 2) {
            for (col in 0 until w / 2) {
                val idx = row * uvStride + col * uvPixel
                if (idx < vBuf.capacity() && idx < uBuf.capacity() && pos + 1 < nv21.size) {
                    nv21[pos++] = vBuf.get(idx)
                    nv21[pos++] = uBuf.get(idx)
                } else {
                    pos += 2
                }
            }
        }

        val yuvImage = YuvImage(nv21, ImageFormat.NV21, w, h, null)
        val out = ByteArrayOutputStream(w * h / 4)
        yuvImage.compressToJpeg(Rect(0, 0, w, h), 92, out)
        val opts = BitmapFactory.Options().apply { inMutable = true }
        return BitmapFactory.decodeByteArray(out.toByteArray(), 0, out.size(), opts)
    }

    private fun drawFrameOverlay(
        canvas: Canvas, w: Int, h: Int, frameTimeMs: Long,
        use24h: Boolean, ddMm: Boolean, address: String,
        isOnline: Boolean, fontWhite: Boolean, contrast: Float
    ) {
        val cal = Calendar.getInstance().apply { timeInMillis = frameTimeMs }
        val hr = cal.get(Calendar.HOUR_OF_DAY)
        val mn = cal.get(Calendar.MINUTE)
        val sc = cal.get(Calendar.SECOND)
        val day = cal.get(Calendar.DAY_OF_MONTH)
        val mon = cal.get(Calendar.MONTH) + 1
        val yr = cal.get(Calendar.YEAR)

        val timeStr = if (use24h) {
            "%02d:%02d:%02d".format(hr, mn, sc)
        } else {
            val h12 = if (hr % 12 == 0) 12 else hr % 12
            val ap = if (hr >= 12) "PM" else "AM"
            "%02d:%02d:%02d %s".format(h12, mn, sc, ap)
        }
        val dateStr = if (ddMm) "%02d/%02d/%d".format(day, mon, yr)
                      else "%02d/%02d/%d".format(mon, day, yr)

        NativeImageProcessor.drawOverlayPublic(
            canvas, w, h, timeStr, dateStr, address, isOnline, fontWhite, contrast)
    }

    private fun findTrack(ext: MediaExtractor, prefix: String): Int {
        for (i in 0 until ext.trackCount) {
            val mime = ext.getTrackFormat(i).getString(MediaFormat.KEY_MIME) ?: continue
            if (mime.startsWith(prefix)) return i
        }
        return -1
    }
}
