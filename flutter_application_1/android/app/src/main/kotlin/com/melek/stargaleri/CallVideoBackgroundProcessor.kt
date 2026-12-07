package com.melek.stargaleri

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Matrix
import com.cloudwebrtc.webrtc.video.LocalVideoTrack
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import org.webrtc.JavaI420Buffer
import org.webrtc.VideoFrame
import java.io.Closeable
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Giden kamera karesinde kisiyi one cikarir, arka plani bulaniklastirir / beyaz /
 * gorsel yapar. Tamamen cihaz icinde calisir; internete ek yuk getirmez.
 *
 * Duzeltmeler (1.18.8):
 * - Kamera karesi telefonda yan gelir (frame.rotation 90/270). Kisi algilayiciya
 *   kare dik cevrilerek verilir; maske koordinatlari geri cevrilir. Eskiden kare
 *   yan verildigi icin kisi bulunamiyor, efekt calismiyordu.
 * - Birlestirme dogrudan YUV duzleminde yapilir; her karede RGB'ye cevirme ve
 *   tam boy Bitmap uretme kalkti (kamera takilmasi ve isinma azalir).
 */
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

    // Kare boyutu degismedikce yeniden kullanilan tamponlar.
    private var y = ByteArray(0); private var u = ByteArray(0); private var v = ByteArray(0)
    private var imageKey = ""; private var imageY = ByteArray(0)
    private var imageU = ByteArray(0); private var imageV = ByteArray(0)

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
        imageKey = ""
        mode = effect
        generation++
        // Maske kisiye ait oldugu icin efekt degisince korunur; yalnizca
        // kapatilinca silinir.
        if (effect == "off") {
            confidence = null; maskWidth = 0; maskHeight = 0
        }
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
            if (width < 16 || height < 16) return frame
            val cw = (width + 1) / 2
            val ch = (height + 1) / 2
            copyPlanes(source, width, height, cw, ch)
            val rotation = ((frame.rotation % 360) + 360) % 360
            scheduleSegmentation(width, height, cw, rotation)
            val mask = confidence ?: return frame
            val mw = maskWidth
            val mh = maskHeight
            if (mw < 1 || mh < 1 || mask.size != mw * mh) return frame

            val alpha = alphaPlane(mask, mw, mh, width, height, rotation)
            val out = JavaI420Buffer.allocate(width, height)
            when (selectedMode) {
                "white" -> composeConstant(out, alpha, width, height, cw, ch, 235, 128, 128)
                "blur" -> composeBlur(out, alpha, width, height, cw, ch)
                "image" -> {
                    val bitmap = sourceImage ?: run { out.release(); return frame }
                    prepareImage(bitmap, width, height, cw, ch)
                    compose(out, alpha, width, height, cw, ch, imageY, imageU, imageV)
                }
                else -> { out.release(); return frame }
            }
            return VideoFrame(out, frame.rotation, frame.timestampNs)
        } catch (_: Exception) {
            return frame
        } finally {
            source.release()
        }
    }

    private fun copyPlanes(source: VideoFrame.I420Buffer, width: Int, height: Int, cw: Int, ch: Int) {
        if (y.size != width * height) y = ByteArray(width * height)
        if (u.size != cw * ch) { u = ByteArray(cw * ch); v = ByteArray(cw * ch) }
        copy(source.dataY, source.strideY, width, height, y)
        copy(source.dataU, source.strideU, cw, ch, u)
        copy(source.dataV, source.strideV, cw, ch, v)
    }

    private fun copy(plane: ByteBuffer, stride: Int, w: Int, h: Int, target: ByteArray) {
        val buffer = plane.duplicate()
        for (row in 0 until h) {
            buffer.position(row * stride)
            buffer.get(target, row * w, w)
        }
    }

    /**
     * Ham karedeki (x, y) noktasinin dik (upright) goruntudeki yeri; kare
     * saat yonunde [rotation] derece cevrilince dik olur.
     */
    private fun alphaPlane(mask: FloatArray, mw: Int, mh: Int, width: Int, height: Int, rotation: Int): ByteArray {
        val alpha = ByteArray(width * height)
        val uprightW = if (rotation == 90 || rotation == 270) height else width
        val uprightH = if (rotation == 90 || rotation == 270) width else height
        for (py in 0 until height) {
            for (px in 0 until width) {
                val ux: Int; val uy: Int
                when (rotation) {
                    90 -> { ux = height - 1 - py; uy = px }
                    180 -> { ux = width - 1 - px; uy = height - 1 - py }
                    270 -> { ux = py; uy = width - 1 - px }
                    else -> { ux = px; uy = py }
                }
                val mx = (ux * mw / uprightW).coerceIn(0, mw - 1)
                val my = (uy * mh / uprightH).coerceIn(0, mh - 1)
                val c = mask[my * mw + mx]
                // 0.25 altinda arka plan, 0.75 ustunde kisi; arasi yumusak gecis.
                val a = ((c - 0.25f) * 2f).coerceIn(0f, 1f)
                alpha[py * width + px] = (a * 255f).toInt().toByte()
            }
        }
        return alpha
    }

    private fun composeConstant(out: JavaI420Buffer, alpha: ByteArray, width: Int, height: Int, cw: Int, ch: Int, by: Int, bu: Int, bv: Int) {
        val oy = out.dataY; val ou = out.dataU; val ov = out.dataV
        for (row in 0 until height) for (col in 0 until width) {
            val i = row * width + col
            oy.put(row * out.strideY + col, mix(y[i], by, alpha[i]))
        }
        for (row in 0 until ch) for (col in 0 until cw) {
            val a = alpha[(row * 2).coerceAtMost(height - 1) * width + (col * 2).coerceAtMost(width - 1)]
            val i = row * cw + col
            ou.put(row * out.strideU + col, mix(u[i], bu, a))
            ov.put(row * out.strideV + col, mix(v[i], bv, a))
        }
    }

    private fun compose(out: JavaI420Buffer, alpha: ByteArray, width: Int, height: Int, cw: Int, ch: Int, by: ByteArray, bu: ByteArray, bv: ByteArray) {
        val oy = out.dataY; val ou = out.dataU; val ov = out.dataV
        for (row in 0 until height) for (col in 0 until width) {
            val i = row * width + col
            oy.put(row * out.strideY + col, mix(y[i], by[i].toInt() and 255, alpha[i]))
        }
        for (row in 0 until ch) for (col in 0 until cw) {
            val a = alpha[(row * 2).coerceAtMost(height - 1) * width + (col * 2).coerceAtMost(width - 1)]
            val i = row * cw + col
            ou.put(row * out.strideU + col, mix(u[i], bu[i].toInt() and 255, a))
            ov.put(row * out.strideV + col, mix(v[i], bv[i].toInt() and 255, a))
        }
    }

    /** Arka plan: duzlemler kucuk kutulara ortalanir, yumusatilir, buyutulerek karistirilir. */
    private fun composeBlur(out: JavaI420Buffer, alpha: ByteArray, width: Int, height: Int, cw: Int, ch: Int) {
        val factor = 16
        val sw = (width + factor - 1) / factor
        val sh = (height + factor - 1) / factor
        val smallY = smooth(shrink(y, width, height, sw, sh, factor), sw, sh)
        val smallU = smooth(shrink(u, cw, ch, sw, sh, factor / 2), sw, sh)
        val smallV = smooth(shrink(v, cw, ch, sw, sh, factor / 2), sw, sh)
        val oy = out.dataY; val ou = out.dataU; val ov = out.dataV
        for (row in 0 until height) for (col in 0 until width) {
            val i = row * width + col
            val bg = sample(smallY, sw, sh, col.toFloat() / factor, row.toFloat() / factor)
            oy.put(row * out.strideY + col, mix(y[i], bg, alpha[i]))
        }
        val half = (factor / 2).toFloat()
        for (row in 0 until ch) for (col in 0 until cw) {
            val a = alpha[(row * 2).coerceAtMost(height - 1) * width + (col * 2).coerceAtMost(width - 1)]
            val i = row * cw + col
            ou.put(row * out.strideU + col, mix(u[i], sample(smallU, sw, sh, col / half, row / half), a))
            ov.put(row * out.strideV + col, mix(v[i], sample(smallV, sw, sh, col / half, row / half), a))
        }
    }

    private fun shrink(plane: ByteArray, w: Int, h: Int, sw: Int, sh: Int, factor: Int): IntArray {
        val sums = IntArray(sw * sh); val counts = IntArray(sw * sh)
        for (row in 0 until h) {
            val sy = (row / factor).coerceAtMost(sh - 1)
            for (col in 0 until w) {
                val k = sy * sw + (col / factor).coerceAtMost(sw - 1)
                sums[k] += plane[row * w + col].toInt() and 255
                counts[k]++
            }
        }
        for (k in sums.indices) sums[k] = if (counts[k] == 0) 128 else sums[k] / counts[k]
        return sums
    }

    /** Iki tur 3x3 kutu yumusatma: kare kenarlari belli olmaz. */
    private fun smooth(values: IntArray, w: Int, h: Int): IntArray {
        var current = values
        repeat(2) {
            val next = IntArray(current.size)
            for (row in 0 until h) for (col in 0 until w) {
                var sum = 0; var count = 0
                for (dy in -1..1) for (dx in -1..1) {
                    val r = row + dy; val c = col + dx
                    if (r in 0 until h && c in 0 until w) { sum += current[r * w + c]; count++ }
                }
                next[row * w + col] = sum / count
            }
            current = next
        }
        return current
    }

    private fun sample(values: IntArray, w: Int, h: Int, fx: Float, fy: Float): Int {
        val x = (fx - 0.5f).coerceIn(0f, (w - 1).toFloat())
        val yy = (fy - 0.5f).coerceIn(0f, (h - 1).toFloat())
        val x0 = x.toInt(); val y0 = yy.toInt()
        val x1 = (x0 + 1).coerceAtMost(w - 1); val y1 = (y0 + 1).coerceAtMost(h - 1)
        val tx = x - x0; val ty = yy - y0
        val top = values[y0 * w + x0] * (1 - tx) + values[y0 * w + x1] * tx
        val bottom = values[y1 * w + x0] * (1 - tx) + values[y1 * w + x1] * tx
        return (top * (1 - ty) + bottom * ty).toInt()
    }

    private fun mix(foreground: Byte, background: Int, alpha: Byte): Byte {
        val a = alpha.toInt() and 255
        val f = foreground.toInt() and 255
        return ((f * a + background * (255 - a)) / 255).toByte()
    }

    /** Kisi algilayiciya kucuk ve dik (yuz yukarida) bir kopya gonderilir. */
    private fun scheduleSegmentation(width: Int, height: Int, cw: Int, rotation: Int) {
        if (!segmentationRunning.compareAndSet(false, true)) return
        val taskGeneration = generation
        var small: Bitmap? = null
        var upright: Bitmap? = null
        try {
            val step = 4
            val sw = width / step
            val sh = height / step
            val pixels = IntArray(sw * sh)
            for (row in 0 until sh) for (col in 0 until sw) {
                val px = col * step; val py = row * step
                val yy = (y[py * width + px].toInt() and 255) - 16
                val ci = (py / 2) * cw + px / 2
                val uu = (u[ci].toInt() and 255) - 128
                val vv = (v[ci].toInt() and 255) - 128
                val c = yy.coerceAtLeast(0)
                val r = ((298 * c + 409 * vv + 128) shr 8).coerceIn(0, 255)
                val g = ((298 * c - 100 * uu - 208 * vv + 128) shr 8).coerceIn(0, 255)
                val b = ((298 * c + 516 * uu + 128) shr 8).coerceIn(0, 255)
                pixels[row * sw + col] = Color.rgb(r, g, b)
            }
            small = Bitmap.createBitmap(pixels, sw, sh, Bitmap.Config.ARGB_8888)
            upright = if (rotation == 0) small else Bitmap.createBitmap(
                small, 0, 0, sw, sh, Matrix().apply { postRotate(rotation.toFloat()) }, false
            )
            if (upright !== small) small.recycle()
            val input = upright
            segmenter.process(InputImage.fromBitmap(input, 0)).addOnCompleteListener { task ->
                try {
                    if (task.isSuccessful && taskGeneration == generation) {
                        val result = task.result
                        val buffer = result.buffer.order(ByteOrder.nativeOrder())
                        val values = FloatArray(result.width * result.height)
                        buffer.rewind()
                        buffer.asFloatBuffer().get(values)
                        maskWidth = result.width
                        maskHeight = result.height
                        confidence = values
                    }
                } catch (_: Exception) {
                    // Son iyi maske kalir; sonraki kare yeniden dener.
                } finally {
                    input.recycle()
                    segmentationRunning.set(false)
                }
            }
        } catch (_: Exception) {
            upright?.recycle()
            if (small != null && small !== upright) small.recycle()
            segmentationRunning.set(false)
        }
    }

    /** Secilen gorsel kare boyutuna bir kez cevrilir (her karede degil). */
    private fun prepareImage(bitmap: Bitmap, width: Int, height: Int, cw: Int, ch: Int) {
        val key = "${System.identityHashCode(bitmap)}:$width:$height"
        if (key == imageKey) return
        val scale = maxOf(width.toFloat() / bitmap.width, height.toFloat() / bitmap.height)
        val scaledWidth = (bitmap.width * scale).toInt().coerceAtLeast(width)
        val scaledHeight = (bitmap.height * scale).toInt().coerceAtLeast(height)
        val scaled = Bitmap.createScaledBitmap(bitmap, scaledWidth, scaledHeight, true)
        val pixels = IntArray(width * height)
        scaled.getPixels(pixels, 0, width, (scaledWidth - width) / 2, (scaledHeight - height) / 2, width, height)
        if (scaled !== bitmap) scaled.recycle()
        imageY = ByteArray(width * height); imageU = ByteArray(cw * ch); imageV = ByteArray(cw * ch)
        for (i in pixels.indices) {
            val c = pixels[i]
            imageY[i] = (((66 * Color.red(c) + 129 * Color.green(c) + 25 * Color.blue(c) + 128) shr 8) + 16)
                .coerceIn(0, 255).toByte()
        }
        for (row in 0 until ch) for (col in 0 until cw) {
            val c = pixels[(row * 2).coerceAtMost(height - 1) * width + (col * 2).coerceAtMost(width - 1)]
            val r = Color.red(c); val g = Color.green(c); val b = Color.blue(c)
            imageU[row * cw + col] = (((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128).coerceIn(0, 255).toByte()
            imageV[row * cw + col] = (((112 * r - 94 * g - 18 * b + 128) shr 8) + 128).coerceIn(0, 255).toByte()
        }
        imageKey = key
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
