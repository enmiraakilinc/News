package com.melek.stargaleri

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import com.cloudwebrtc.webrtc.video.LocalVideoTrack
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import org.webrtc.JavaI420Buffer
import org.webrtc.VideoFrame
import java.io.Closeable
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean

/** On-device foreground mask and background compositing on the outgoing camera frames. */
internal class CallVideoBackgroundProcessor : LocalVideoTrack.ExternalVideoFrameProcessing, Closeable {
    @Volatile private var mode = "off"
    @Volatile private var generation = 0
    @Volatile private var sourceImage: Bitmap? = null
    @Volatile private var confidence: FloatArray? = null
    @Volatile private var maskWidth = 0
    @Volatile private var maskHeight = 0
    private val segmentationRunning = AtomicBoolean(false)
    private val segmenter = Segmentation.getClient(
        SelfieSegmenterOptions.Builder()
            .setDetectorMode(SelfieSegmenterOptions.STREAM_MODE)
            .enableRawSizeMask()
            .build()
    )

    @Synchronized
    fun configure(effect: String, imageBytes: ByteArray?) {
        val replacement = if (effect == "image" && imageBytes != null) {
            BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size)
        } else null
        if (effect == "image" && replacement == null) {
            throw IllegalArgumentException("Seçilen görsel okunamadı.")
        }
        val oldImage = sourceImage
        sourceImage = replacement
        mode = effect
        generation++
        confidence = null
        maskWidth = 0
        maskHeight = 0
        oldImage?.takeIf { it !== replacement }?.recycle()
    }

    @Synchronized
    override fun onFrame(frame: VideoFrame): VideoFrame {
        val selectedMode = mode
        if (selectedMode == "off") return frame
        val source = try { frame.buffer.toI420() ?: return frame } catch (_: Exception) { return frame }
        try {
            val width = source.width
            val height = source.height
            if (width < 2 || height < 2) return frame
            val pixels = toArgb(source, width, height)
            scheduleSegmentation(pixels, width, height)
            val mask = confidence ?: return frame
            val mw = maskWidth
            val mh = maskHeight
            if (mw < 1 || mh < 1 || mask.size != mw * mh) return frame
            val backgroundPixels = when (selectedMode) {
                "white" -> IntArray(pixels.size) { Color.WHITE }
                "image" -> sourceImage?.let { fitImage(it, width, height) } ?: return frame
                "blur" -> blurredBackground(pixels, width, height)
                else -> return frame
            }
            val output = IntArray(pixels.size)
            for (y in 0 until height) {
                val my = (y * mh / height).coerceIn(0, mh - 1)
                for (x in 0 until width) {
                    val index = y * width + x
                    val mx = (x * mw / width).coerceIn(0, mw - 1)
                    val foreground = mask[my * mw + mx].coerceIn(0f, 1f)
                    val alpha = ((foreground - 0.18f) / 0.64f).coerceIn(0f, 1f)
                    val fg = pixels[index]
                    val bg = backgroundPixels[index]
                    output[index] = blend(fg, bg, alpha)
                }
            }
            return VideoFrame(toI420(output, width, height), frame.rotation, frame.timestampNs)
        } catch (_: Exception) {
            return frame
        } finally {
            source.release()
        }
    }

    private fun scheduleSegmentation(pixels: IntArray, width: Int, height: Int) {
        if (!segmentationRunning.compareAndSet(false, true)) return
        val taskGeneration = generation
        val targetWidth = 320
        val targetHeight = 256
        var small: Bitmap? = null
        try {
            val maskInput = Bitmap.createBitmap(targetWidth, targetHeight, Bitmap.Config.ARGB_8888)
            small = maskInput
            val frameBitmap = Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
            Canvas(maskInput).drawBitmap(frameBitmap, null, android.graphics.Rect(0, 0, targetWidth, targetHeight), Paint(Paint.FILTER_BITMAP_FLAG))
            frameBitmap.recycle()
            segmenter.process(InputImage.fromBitmap(maskInput, 0)).addOnCompleteListener { task ->
                try {
                    if (task.isSuccessful && taskGeneration == generation) {
                        val result = task.result
                        val buffer = result.buffer.order(ByteOrder.nativeOrder())
                        val values = FloatArray(result.width * result.height)
                        buffer.rewind()
                        for (index in values.indices) values[index] = buffer.float
                        maskWidth = result.width
                        maskHeight = result.height
                        confidence = values
                    }
                } catch (_: Exception) {
                    // Keep the last good mask; the next camera frame will retry.
                } finally {
                    maskInput.recycle()
                    segmentationRunning.set(false)
                }
            }
        } catch (_: Exception) {
            small?.recycle()
            segmentationRunning.set(false)
        }
    }

    private fun toArgb(input: VideoFrame.I420Buffer, width: Int, height: Int): IntArray {
        val yPlane = input.dataY
        val uPlane = input.dataU
        val vPlane = input.dataV
        val out = IntArray(width * height)
        for (y in 0 until height) for (x in 0 until width) {
            val yy = (yPlane.get(y * input.strideY + x).toInt() and 255) - 16
            val uu = (uPlane.get((y / 2) * input.strideU + x / 2).toInt() and 255) - 128
            val vv = (vPlane.get((y / 2) * input.strideV + x / 2).toInt() and 255) - 128
            val c = yy.coerceAtLeast(0)
            val r = ((298 * c + 409 * vv + 128) shr 8).coerceIn(0, 255)
            val g = ((298 * c - 100 * uu - 208 * vv + 128) shr 8).coerceIn(0, 255)
            val b = ((298 * c + 516 * uu + 128) shr 8).coerceIn(0, 255)
            out[y * width + x] = Color.rgb(r, g, b)
        }
        return out
    }

    private fun blurredBackground(pixels: IntArray, width: Int, height: Int): IntArray {
        val smallWidth = (width / 12).coerceAtLeast(1)
        val smallHeight = (height / 12).coerceAtLeast(1)
        val source = Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
        val small = Bitmap.createScaledBitmap(source, smallWidth, smallHeight, true)
        val blurred = Bitmap.createScaledBitmap(small, width, height, true)
        val result = IntArray(width * height)
        blurred.getPixels(result, 0, width, 0, 0, width, height)
        source.recycle()
        if (small !== source) small.recycle()
        if (blurred !== small) blurred.recycle()
        return result
    }

    private fun fitImage(bitmap: Bitmap, width: Int, height: Int): IntArray {
        val scale = maxOf(width.toFloat() / bitmap.width, height.toFloat() / bitmap.height)
        val scaledWidth = (bitmap.width * scale).toInt().coerceAtLeast(width)
        val scaledHeight = (bitmap.height * scale).toInt().coerceAtLeast(height)
        val scaled = Bitmap.createScaledBitmap(bitmap, scaledWidth, scaledHeight, true)
        val left = (scaledWidth - width) / 2
        val top = (scaledHeight - height) / 2
        val result = IntArray(width * height)
        scaled.getPixels(result, 0, width, left, top, width, height)
        if (scaled !== bitmap) scaled.recycle()
        return result
    }

    private fun blend(foreground: Int, background: Int, alpha: Float): Int {
        val inverse = 1f - alpha
        val r = (Color.red(foreground) * alpha + Color.red(background) * inverse).toInt()
        val g = (Color.green(foreground) * alpha + Color.green(background) * inverse).toInt()
        val b = (Color.blue(foreground) * alpha + Color.blue(background) * inverse).toInt()
        return Color.rgb(r, g, b)
    }

    private fun toI420(pixels: IntArray, width: Int, height: Int): JavaI420Buffer {
        val buffer = JavaI420Buffer.allocate(width, height)
        val yPlane = buffer.dataY
        val uPlane = buffer.dataU
        val vPlane = buffer.dataV
        for (y in 0 until height) for (x in 0 until width) {
            val color = pixels[y * width + x]
            val r = Color.red(color); val g = Color.green(color); val b = Color.blue(color)
            val value = (((66 * r + 129 * g + 25 * b + 128) shr 8) + 16).coerceIn(0, 255)
            yPlane.put(y * buffer.strideY + x, value.toByte())
        }
        for (y in 0 until height step 2) for (x in 0 until width step 2) {
            var u = 0; var v = 0; var count = 0
            for (dy in 0..1) for (dx in 0..1) {
                val px = x + dx; val py = y + dy
                if (px < width && py < height) {
                    val color = pixels[py * width + px]
                    val r = Color.red(color); val g = Color.green(color); val b = Color.blue(color)
                    u += (((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128).coerceIn(0, 255)
                    v += (((112 * r - 94 * g - 18 * b + 128) shr 8) + 128).coerceIn(0, 255)
                    count++
                }
            }
            val indexU = (y / 2) * buffer.strideU + x / 2
            val indexV = (y / 2) * buffer.strideV + x / 2
            uPlane.put(indexU, (u / count).toByte())
            vPlane.put(indexV, (v / count).toByte())
        }
        return buffer
    }

    @Synchronized
    override fun close() {
        mode = "off"
        generation++
        sourceImage?.recycle()
        sourceImage = null
        confidence = null
        segmenter.close()
    }
}
