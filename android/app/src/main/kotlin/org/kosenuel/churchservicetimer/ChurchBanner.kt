package org.kosenuel.churchservicetimer

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.media.ExifInterface
import android.net.Uri
import android.util.Base64
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream

/** Imports a private, metadata-free 3:1 copy. The selected original is untouched. */
object ChurchBanner {
    /** The picked image as decoded, and the size of the file it came from. */
    private class Decoded(val image: Bitmap, val sourceWidth: Int, val sourceHeight: Int, val sourceBytes: Int)

    /** Reads, checks and decodes the picked image, turned upright. */
    private fun decodeUpright(context: Context, uri: Uri): Bitmap = decodeChecked(context, uri, 5_000_000, 40_000_000).image

    /**
     * Reads, checks and decodes the picked image, turned upright, at most 2400 px on its longer
     * side: decoded at that size (inSampleSize), never in full.
     */
    private fun decodeChecked(context: Context, uri: Uri, maxBytes: Int, maxPixels: Long): Decoded {
        val bytes = ByteArrayOutputStream()
        (context.contentResolver.openInputStream(uri) ?: error("Cannot open selected image")).use { input ->
            val buffer = ByteArray(8192)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                require(bytes.size() + n <= maxBytes) { "Choose an image no larger than ${maxBytes / 1_000_000} MB." }
                bytes.write(buffer, 0, n)
            }
        }
        val raw = bytes.toByteArray()
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(raw, 0, raw.size, bounds)
        require(bounds.outMimeType in setOf("image/jpeg", "image/png", "image/webp")) { "Choose a JPEG, PNG or WebP image." }
        require(bounds.outWidth > 0 && bounds.outHeight > 0 && bounds.outWidth.toLong() * bounds.outHeight <= maxPixels) { "Choose an image up to ${maxPixels / 1_000_000} megapixels." }
        val orientation = try {
            ExifInterface(ByteArrayInputStream(raw)).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        } catch (_: Exception) { ExifInterface.ORIENTATION_NORMAL }
        val options = BitmapFactory.Options().apply {
            inSampleSize = 1
            while (maxOf(bounds.outWidth, bounds.outHeight) / inSampleSize > 2400) inSampleSize *= 2
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val decoded = BitmapFactory.decodeByteArray(raw, 0, raw.size, options) ?: error("This image could not be decoded.")
        val transform = Matrix().apply {
            when (orientation) {
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> setScale(-1f, 1f)
                ExifInterface.ORIENTATION_ROTATE_180 -> setRotate(180f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> setScale(1f, -1f)
                ExifInterface.ORIENTATION_TRANSPOSE -> { setRotate(90f); postScale(-1f, 1f) }
                ExifInterface.ORIENTATION_ROTATE_90 -> setRotate(90f)
                ExifInterface.ORIENTATION_TRANSVERSE -> { setRotate(-90f); postScale(-1f, 1f) }
                ExifInterface.ORIENTATION_ROTATE_270 -> setRotate(-90f)
            }
        }
        try {
            val image = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, transform, true)
            if (image !== decoded) decoded.recycle()
            return Decoded(image, bounds.outWidth, bounds.outHeight, raw.size)
        } catch (e: Throwable) {
            decoded.recycle()
            throw e
        }
    }

    /** A copy for the logo: upright, metadata-free and at most 1600 px on its longer side. */
    fun readPhoto(context: Context, uri: Uri): String = copyOf(decodeUpright(context, uri), 1600)

    /**
     * A picture for a slide or the Standby screen: upright, metadata-free, at most 1920 px on
     * its longer side, with the size of the file it came from (for the warning about heavy files).
     * Files up to 30 MB and 100 megapixels are taken.
     */
    fun readSlidePicture(context: Context, uri: Uri, name: String): Map<String, Any> {
        val d = decodeChecked(context, uri, 30_000_000, 100_000_000)
        return mapOf(
            "data" to copyOf(d.image, 1920),
            "name" to name,
            "sourceWidth" to d.sourceWidth,
            "sourceHeight" to d.sourceHeight,
            "sourceBytes" to d.sourceBytes,
        )
    }

    /** [image] at most [most] px on its longer side, as base64 PNG with transparency, else JPEG. Recycles [image]. */
    private fun copyOf(image: Bitmap, most: Int): String {
        var scaled: Bitmap? = null
        try {
            val longest = maxOf(image.width, image.height)
            val output = if (longest <= most) image else {
                val factor = most.toFloat() / longest
                Bitmap.createScaledBitmap(image, (image.width * factor).toInt().coerceAtLeast(1), (image.height * factor).toInt().coerceAtLeast(1), true).also { scaled = it }
            }
            val encoded = ByteArrayOutputStream()
            // PNG when the photo has transparency, so a logo on a clear
            // background is not turned black; JPEG keeps other photos small.
            val format = if (output.hasAlpha()) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
            check(output.compress(format, 92, encoded)) { "Could not prepare the photo." }
            return Base64.encodeToString(encoded.toByteArray(), Base64.NO_WRAP)
        } finally {
            scaled?.recycle()
            image.recycle()
        }
    }

    fun read(context: Context, uri: Uri): String {
        val image = decodeUpright(context, uri)
        var output: Bitmap? = null
        try {
            val result = Bitmap.createBitmap(600, 200, Bitmap.Config.ARGB_8888)
            output = result
            val frame = bannerFrame(image.width, image.height)
            Canvas(result).drawBitmap(image, null, RectF(frame.left, frame.top, frame.right, frame.bottom), Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
            val encoded = ByteArrayOutputStream()
            check(result.compress(Bitmap.CompressFormat.PNG, 100, encoded)) { "Could not prepare banner." }
            require(encoded.size() <= 500_000) { "Image could not be reduced to the banner size." }
            return Base64.encodeToString(encoded.toByteArray(), Base64.NO_WRAP)
        } finally {
            output?.recycle()
            image.recycle()
        }
    }
}
