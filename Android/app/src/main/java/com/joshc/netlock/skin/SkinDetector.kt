package com.joshc.netlock.skin

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import java.io.ByteArrayOutputStream

/**
 * Finds skin pixels and covers them with solid grey. Videos and animated images
 * are not handled.
 */
object SkinDetector {
    private const val MIN_SKIN_RATIO = 0.015
    private const val GREY = 0xFF808080.toInt()

    fun isSkin(r: Int, g: Int, b: Int): Boolean {
        val max = maxOf(r, g, b)
        val min = minOf(r, g, b)
        val chroma = max - min
        if (max < 25 || chroma < 8) return false

        val cb = 128 - 0.168736 * r - 0.331264 * g + 0.5 * b
        val cr = 128 + 0.5 * r - 0.418688 * g - 0.081312 * b
        val yccRule = cb >= 72 && cb <= 132 && cr >= 128 && cr <= 184

        val rgbRule =
            r > 60 && g > 30 && b > 15 &&
                r > g && r > b && chroma > 10 && r - g > 6
        val brightRule =
            r > 220 && g > 190 && b > 150 &&
                r >= g && g >= b && r - b <= 80

        val hue: Double = when (max) {
            r -> (((g - b).toDouble() / chroma) % 6)
            g -> ((b - r).toDouble() / chroma + 2)
            else -> ((r - g).toDouble() / chroma + 4)
        }.let { h ->
            val deg = h * 60
            if (deg < 0) deg + 360 else deg
        }
        val sat = chroma.toDouble() / max
        val hsvRule = (hue <= 55 || hue >= 330) && sat >= 0.06 && sat <= 0.85
        return (yccRule && hsvRule) || rgbRule || brightRule
    }

    /** Returns masked bytes, or null when the image has no skin or cannot be changed. */
    fun maskBytes(bytes: ByteArray, contentType: String?): ByteArray? {
        if (bytes.size > 12 * 1024 * 1024) return null
        val type = contentType?.lowercase() ?: ""
        if (type.contains("gif") || type.contains("svg")) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth < 72 || bounds.outHeight < 72) return null
        val pixelsCount = bounds.outWidth.toLong() * bounds.outHeight
        if (pixelsCount > 24_000_000L) return null

        val source = try {
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        } catch (_: Throwable) {
            null
        } ?: return null
        val masked = maskBitmap(source) ?: return null
        val out = ByteArrayOutputStream()
        val png = source.hasAlpha() || type.contains("png")
        val ok = if (png) {
            masked.compress(Bitmap.CompressFormat.PNG, 100, out)
        } else {
            masked.compress(Bitmap.CompressFormat.JPEG, 92, out)
        }
        if (source !== masked) masked.recycle()
        source.recycle()
        return if (ok) out.toByteArray() else null
    }

    fun maskBitmap(source: Bitmap): Bitmap? {
        val w = source.width
        val h = source.height
        val pixels = IntArray(w * h)
        source.getPixels(pixels, 0, w, 0, 0, w, h)
        val mask = ByteArray(w * h)
        var total = 0
        for (i in pixels.indices) {
            val c = pixels[i]
            if (Color.alpha(c) < 128) continue
            total++
            if (isSkin(Color.red(c), Color.green(c), Color.blue(c))) mask[i] = 1
        }
        if (total < 100) return null
        val clean = removeSmallComponents(mask, w, h)
        var skin = 0
        for (v in clean) skin += v.toInt()
        if (skin < 24 || skin.toDouble() / total < MIN_SKIN_RATIO) return null

        val grow = maxOf(1, Math.round(minOf(w, h) * 0.018f))
        val grown = ByteArray(w * h)
        for (y in 0 until h) {
            for (x in 0 until w) {
                if (clean[y * w + x].toInt() == 0) continue
                val y0 = maxOf(0, y - grow)
                val y1 = minOf(h - 1, y + grow)
                val x0 = maxOf(0, x - grow)
                val x1 = minOf(w - 1, x + grow)
                for (yy in y0..y1) {
                    val row = yy * w
                    for (xx in x0..x1) grown[row + xx] = 1
                }
            }
        }
        val out = source.copy(Bitmap.Config.ARGB_8888, true) ?: return null
        for (i in pixels.indices) {
            if (grown[i].toInt() != 0) pixels[i] = GREY
        }
        out.setPixels(pixels, 0, w, 0, 0, w, h)
        return out
    }

    private fun removeSmallComponents(mask: ByteArray, w: Int, h: Int): ByteArray {
        val minArea = maxOf(20, Math.round(w * h * 0.0005f))
        val visited = ByteArray(w * h)
        val keep = ByteArray(w * h)
        val stack = IntArray(w * h)
        val group = IntArray(w * h)
        for (start in mask.indices) {
            if (visited[start].toInt() != 0 || mask[start].toInt() == 0) continue
            var sp = 0
            var gs = 0
            stack[sp++] = start
            visited[start] = 1
            while (sp > 0) {
                val p = stack[--sp]
                group[gs++] = p
                val x = p % w
                val y = p / w
                for (dy in -1..1) {
                    val ny = y + dy
                    if (ny < 0 || ny >= h) continue
                    for (dx in -1..1) {
                        val nx = x + dx
                        if (nx < 0 || nx >= w) continue
                        val q = ny * w + nx
                        if (mask[q].toInt() != 0 && visited[q].toInt() == 0) {
                            visited[q] = 1
                            stack[sp++] = q
                        }
                    }
                }
            }
            if (gs >= minArea) {
                for (i in 0 until gs) keep[group[i]] = 1
            }
        }
        return keep
    }
}
