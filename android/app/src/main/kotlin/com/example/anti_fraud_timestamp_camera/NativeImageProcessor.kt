package com.example.anti_fraud_timestamp_camera

import android.graphics.*
import android.media.ExifInterface
import android.util.Log
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Hardware-accelerated image burn pipeline — two modes:
 *
 * 1. burnFromJpeg()  — traditional: decode JPEG → overlay → re-encode
 * 2. burnFromYuv()   — ZSL stream: YUV420 → NV21 → HW JPEG → Bitmap → overlay → encode
 *
 * Both use BitmapFactory (libjpeg-turbo HW decoder) + Android Canvas (Skia GPU) +
 * Bitmap.compress (HW JPEG encoder). Everything in native heap.
 */
object NativeImageProcessor {
    private const val TAG = "NativeImageProcessor"

    // ─────────────────────────────────────────────────────────────────────────
    // ZSL stream capture: YUV420 → final JPEG with overlay (~80-150ms)
    // ─────────────────────────────────────────────────────────────────────────

    fun burnFromYuv(
        yBytes: ByteArray, uBytes: ByteArray, vBytes: ByteArray,
        width: Int, height: Int,
        yRowStride: Int, uvRowStride: Int, uvPixelStride: Int,
        sensorRotation: Int,
        viewportAspect: Double,
        timeStr: String, dateStr: String, address: String,
        isOnline: Boolean, fontWhite: Boolean, contrast: Double
    ): ByteArray? {
        try {
            // 1. YUV420 → NV21 byte rearrangement (no color math, ~5ms)
            val nv21 = yuv420ToNv21(yBytes, uBytes, vBytes, width, height,
                yRowStride, uvRowStride, uvPixelStride)

            // 2. NV21 → JPEG via hardware encoder (~15ms)
            val yuvImage = YuvImage(nv21, ImageFormat.NV21, width, height, null)
            val jpegStream = ByteArrayOutputStream(width * height / 4)
            yuvImage.compressToJpeg(Rect(0, 0, width, height), 95, jpegStream)

            // 3. JPEG → Bitmap via hardware decoder (~10ms)
            val opts = BitmapFactory.Options().apply { inMutable = true }
            var bmp = BitmapFactory.decodeByteArray(
                jpegStream.toByteArray(), 0, jpegStream.size(), opts) ?: return null

            // 4. Rotate to match device orientation
            if (sensorRotation != 0) {
                val matrix = Matrix().apply { postRotate(sensorRotation.toFloat()) }
                val rotated = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true)
                if (rotated !== bmp) bmp.recycle()
                bmp = rotated
            }

            // 5. Crop to viewport aspect
            bmp = cropToAspect(bmp, viewportAspect)

            // 6. Draw overlay
            val canvas = Canvas(bmp)
            drawOverlay(canvas, bmp.width, bmp.height,
                timeStr, dateStr, address, isOnline, fontWhite, contrast.toFloat())

            // 7. Final JPEG encode (~20ms)
            val out = ByteArrayOutputStream(bmp.byteCount / 6)
            bmp.compress(Bitmap.CompressFormat.JPEG, 92, out)
            bmp.recycle()
            return out.toByteArray()

        } catch (e: Exception) {
            Log.e(TAG, "burnFromYuv error", e)
            return null
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Traditional JPEG-based capture (fallback)
    // ─────────────────────────────────────────────────────────────────────────

    fun burnOverlay(
        jpegBytes: ByteArray, viewportAspect: Double,
        timeStr: String, dateStr: String, address: String,
        isOnline: Boolean, fontWhite: Boolean, contrast: Double
    ): ByteArray? {
        try {
            val opts = BitmapFactory.Options().apply { inMutable = true }
            var bmp = BitmapFactory.decodeByteArray(jpegBytes, 0, jpegBytes.size, opts)
                ?: return null
            bmp = applyExifRotation(jpegBytes, bmp)
            bmp = cropToAspect(bmp, viewportAspect)
            val canvas = Canvas(bmp)
            drawOverlay(canvas, bmp.width, bmp.height,
                timeStr, dateStr, address, isOnline, fontWhite, contrast.toFloat())
            val out = ByteArrayOutputStream(bmp.byteCount / 6)
            bmp.compress(Bitmap.CompressFormat.JPEG, 92, out)
            bmp.recycle()
            return out.toByteArray()
        } catch (e: Exception) {
            Log.e(TAG, "burnOverlay error", e)
            return null
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // YUV420 → NV21 conversion (byte rearrangement only, no color math)
    // ─────────────────────────────────────────────────────────────────────────

    private fun yuv420ToNv21(
        yBytes: ByteArray, uBytes: ByteArray, vBytes: ByteArray,
        width: Int, height: Int,
        yRowStride: Int, uvRowStride: Int, uvPixelStride: Int
    ): ByteArray {
        val nv21 = ByteArray(width * height + width * height / 2)
        val ySize = width * height

        // Copy Y plane (handle stride padding)
        if (yRowStride == width) {
            val copyLen = minOf(yBytes.size, ySize)
            System.arraycopy(yBytes, 0, nv21, 0, copyLen)
        } else {
            for (row in 0 until height) {
                val srcOff = row * yRowStride
                val dstOff = row * width
                val copyLen = minOf(width, yBytes.size - srcOff)
                if (copyLen <= 0) break
                System.arraycopy(yBytes, srcOff, nv21, dstOff, copyLen)
            }
        }

        // Interleave V,U into NV21 format — always use general path
        // (fast path assumptions about buffer size are unreliable across devices)
        val uvHeight = height / 2
        val uvWidth = width / 2
        var pos = ySize

        for (row in 0 until uvHeight) {
            for (col in 0 until uvWidth) {
                val idx = row * uvRowStride + col * uvPixelStride
                if (idx < vBytes.size && idx < uBytes.size && pos + 1 < nv21.size) {
                    nv21[pos++] = vBytes[idx]
                    nv21[pos++] = uBytes[idx]
                } else {
                    pos += 2
                }
            }
        }

        return nv21
    }

    // ─────────────────────────────────────────────────────────────────────────
    // EXIF rotation
    // ─────────────────────────────────────────────────────────────────────────

    private fun applyExifRotation(jpegBytes: ByteArray, src: Bitmap): Bitmap {
        return try {
            val exif = ExifInterface(ByteArrayInputStream(jpegBytes))
            val orientation = exif.getAttributeInt(
                ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            val matrix = Matrix()
            when (orientation) {
                ExifInterface.ORIENTATION_ROTATE_90  -> matrix.postRotate(90f)
                ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
                ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.preScale(-1f, 1f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL   -> matrix.preScale(1f, -1f)
                else -> return src
            }
            val rotated = Bitmap.createBitmap(src, 0, 0, src.width, src.height, matrix, true)
            if (rotated !== src) src.recycle()
            rotated
        } catch (e: Exception) {
            if (src.width > src.height) {
                val matrix = Matrix().apply { postRotate(90f) }
                val rotated = Bitmap.createBitmap(src, 0, 0, src.width, src.height, matrix, true)
                if (rotated !== src) src.recycle()
                rotated
            } else src
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Crop to viewport aspect (center crop)
    // ─────────────────────────────────────────────────────────────────────────

    private fun cropToAspect(src: Bitmap, vpAspect: Double): Bitmap {
        val w = src.width.toDouble()
        val h = src.height.toDouble()
        val cropW: Int; val cropH: Int; val cropX: Int; val cropY: Int

        if (w / h > vpAspect) {
            cropH = src.height
            cropW = (h * vpAspect).roundToInt().coerceIn(1, src.width)
            cropX = ((src.width - cropW) / 2); cropY = 0
        } else {
            cropW = src.width
            cropH = (w / vpAspect).roundToInt().coerceIn(1, src.height)
            cropX = 0; cropY = ((src.height - cropH) / 2)
        }
        if (cropW == src.width && cropH == src.height) return src

        val cropped = Bitmap.createBitmap(src, cropX, cropY, cropW, cropH)
        if (cropped !== src) src.recycle()
        return cropped
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Pure text overlay — no backgrounds, drop shadow for legibility.
    // Matches OverlayPainter exactly.
    // ─────────────────────────────────────────────────────────────────────────

    fun drawOverlayPublic(
        canvas: Canvas, w: Int, h: Int,
        timeStr: String, dateStr: String, address: String,
        isOnline: Boolean, fontWhite: Boolean, contrast: Float
    ) = drawOverlay(canvas, w, h, timeStr, dateStr, address, isOnline, fontWhite, contrast)

    // Top-right, center-aligned block, accent bar right — matches Dart OverlayPainter
    private fun drawOverlay(
        canvas: Canvas, w: Int, h: Int,
        timeStr: String, dateStr: String, address: String,
        isOnline: Boolean, fontWhite: Boolean, contrast: Float
    ) {
        val wf = w.toFloat(); val hf = h.toFloat()
        val margin = wf * 0.04f; val sOff = wf * 0.002f
        val tc = if (fontWhite) Color.WHITE else Color.BLACK
        val sc = Color.argb(0xDD, 0, 0, 0)
        val accent = if (isOnline) Color.rgb(0, 230, 118) else Color.rgb(255, 214, 0)
        val label = if (isOnline) "VERIFIED METADATA" else "UNVERIFIED METADATA"
        val tz = java.util.TimeZone.getDefault().getDisplayName(false, java.util.TimeZone.SHORT)

        val headerP = makePaint(tc, wf * 0.034f, accent, Typeface.create("sans-serif-black", Typeface.BOLD), 2.5f)
        headerP.color = accent
        val dateP = makePaint(tc, wf * 0.055f, tc, Typeface.create("sans-serif", Typeface.BOLD), 2.0f)
        val timeP = makePaint(tc, wf * 0.095f, tc, Typeface.create("sans-serif-black", Typeface.BOLD), 1.5f)
        val tzP = makePaint(tc, wf * 0.03f, Color.argb(115, Color.red(tc), Color.green(tc), Color.blue(tc)),
            Typeface.create("sans-serif-medium", Typeface.BOLD), 0.8f)
        val addrP = makePaint(tc, wf * 0.025f, Color.argb(140, Color.red(tc), Color.green(tc), Color.blue(tc)),
            Typeface.create("sans-serif-medium", Typeface.BOLD), 1.0f)
        val wmP = makePaint(tc, wf * 0.032f, Color.argb(46, Color.red(tc), Color.green(tc), Color.blue(tc)),
            Typeface.create("sans-serif", Typeface.BOLD), 1.5f)

        val headerW = headerP.measureText(label) + wf * 0.04f
        val dateW = dateP.measureText(dateStr)
        val timeW = timeP.measureText(timeStr)
        val tzW = tzP.measureText(tz)
        val addrW = if (address.isNotEmpty()) addrP.measureText(address.uppercase()) else 0f
        val blockW = maxOf(headerW, dateW, timeW + wf * 0.012f + tzW, addrW)

        val hH = headerP.fontMetrics.let { it.descent - it.ascent }
        val dH = dateP.fontMetrics.let { it.descent - it.ascent }
        val tH = timeP.fontMetrics.let { it.descent - it.ascent }
        val dotR = wf * 0.009f; val barW = wf * 0.005f; val barGap = wf * 0.012f
        val g1 = wf * 0.012f; val g2 = wf * 0.008f; val rG = wf * 0.012f; val g3 = wf * 0.006f

        // Top-right: block right edge = w - margin - barGap - barW
        val bR = wf - margin - barGap - barW
        val bL = bR - blockW
        fun cx(tw: Float) = bL + (blockW - tw) / 2f

        var y = margin

        // ● HEADER
        val hx = cx(headerP.measureText(label)) - dotR - wf * 0.008f
        canvas.drawCircle(hx + dotR + sOff, y + hH / 2 + sOff, dotR + sOff, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sc })
        canvas.drawCircle(hx + dotR, y + hH / 2, dotR, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = accent })
        val hSP = Paint(headerP).apply { color = sc }
        canvas.drawText(label, hx + dotR * 2 + wf * 0.008f + sOff, y - headerP.fontMetrics.ascent + sOff, hSP)
        canvas.drawText(label, hx + dotR * 2 + wf * 0.008f, y - headerP.fontMetrics.ascent, headerP)
        y += hH + g1

        // DATE
        val dSP = Paint(dateP).apply { color = sc }
        canvas.drawText(dateStr, cx(dateW) + sOff, y - dateP.fontMetrics.ascent + sOff, dSP)
        canvas.drawText(dateStr, cx(dateW), y - dateP.fontMetrics.ascent, dateP)
        y += dH + g2

        // RULE
        val ruleY = y + rG / 2
        canvas.drawLine(bL + sOff, ruleY + sOff, bR + sOff, ruleY + sOff,
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sc; strokeWidth = wf * 0.002f })
        canvas.drawLine(bL, ruleY, bR, ruleY,
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(76, Color.red(tc), Color.green(tc), Color.blue(tc)); strokeWidth = wf * 0.002f })
        y += rG

        // ACCENT BAR
        canvas.drawRoundRect(RectF(bR + barGap, margin, bR + barGap + barW, ruleY),
            barW / 2, barW / 2,
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(140, Color.red(accent), Color.green(accent), Color.blue(accent)) })

        // TIME + TZ
        val tSP = Paint(timeP).apply { color = sc }
        val tx = cx(timeW)
        canvas.drawText(timeStr, tx + sOff, y - timeP.fontMetrics.ascent + sOff, tSP)
        canvas.drawText(timeStr, tx, y - timeP.fontMetrics.ascent, timeP)
        val tzSP = Paint(tzP).apply { color = sc }
        val tzY = y + tH - (tzP.fontMetrics.descent - tzP.fontMetrics.ascent) - wf * 0.005f
        canvas.drawText(tz, tx + timeW + wf * 0.012f + sOff, tzY - tzP.fontMetrics.ascent + sOff, tzSP)
        canvas.drawText(tz, tx + timeW + wf * 0.012f, tzY - tzP.fontMetrics.ascent, tzP)
        y += tH + g3

        // ADDRESS
        if (address.isNotEmpty()) {
            val aSP = Paint(addrP).apply { color = sc }
            canvas.drawText(address.uppercase(), cx(addrW) + sOff, y - addrP.fontMetrics.ascent + sOff, aSP)
            canvas.drawText(address.uppercase(), cx(addrW), y - addrP.fontMetrics.ascent, addrP)
        }

        // WATERMARK bottom-right
        wmP.textAlign = Paint.Align.RIGHT
        val wSP = Paint(wmP).apply { color = sc }
        canvas.drawText("TimeSnap", wf - margin + sOff, hf - margin + sOff, wSP)
        canvas.drawText("TimeSnap", wf - margin, hf - margin, wmP)
    }

    private fun drawS(canvas: Canvas, text: String, x: Float, y: Float,
                      shadow: Paint, paint: Paint, off: Float) {
        canvas.drawText(text, x, y, shadow)
        canvas.drawText(text, x - off, y - off, paint)
    }

    private fun makePaint(baseColor: Int, size: Float, color: Int, tf: Typeface, spacing: Float): Paint {
        return Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color; textSize = size; typeface = tf; letterSpacing = spacing / size
        }
    }
}
