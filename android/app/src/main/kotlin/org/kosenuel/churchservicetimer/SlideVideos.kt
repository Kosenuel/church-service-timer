package org.kosenuel.churchservicetimer

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream

/**
 * Videos for slides and the Standby screen. The picker gives a content address, not a path, so
 * the picked video is copied once into the app's own folder for the app to check (it reads the
 * MP4's table of contents in Dart) and keep; the app moves the copy into place or deletes it.
 * The first frame is read with the system's MediaMetadataRetriever, which uses the same
 * decoders the player does, so a video whose first frame cannot be read cannot be played here.
 */
object SlideVideos {
    /** The largest video the app takes (the Dart side says the same). */
    private const val MAX_BYTES = 4_000_000_000L

    /** Copies the picked video into slide-videos/ as a file the app reads and keeps. */
    fun copyPicked(context: Context, uri: Uri, name: String): Map<String, Any> {
        val dir = File(context.filesDir, "slide-videos").apply { mkdirs() }
        val copy = File(dir, "picked-${System.currentTimeMillis()}.part")
        var total = 0L
        try {
            (context.contentResolver.openInputStream(uri) ?: error("Cannot open the selected video")).use { input ->
                FileOutputStream(copy).use { out ->
                    val buffer = ByteArray(1 shl 16)
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        total += n
                        require(total <= MAX_BYTES) { "This video is larger than 4 GB. Choose a shorter one." }
                        out.write(buffer, 0, n)
                    }
                    out.fd.sync()
                }
            }
        } catch (e: Throwable) {
            copy.delete()
            throw e
        }
        return mapOf("video" to copy.path, "name" to name, "sourceBytes" to total, "temporary" to true)
    }

    /**
     * The first frame of the video at [path], upright (the retriever turns a video filmed on
     * its side), at most 1920 px on its longer side, as JPEG; null when it cannot be decoded.
     */
    fun firstFrame(path: String): ByteArray? {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(path)
            val frame = retriever.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC) ?: return null
            var scaled: Bitmap? = null
            try {
                val longest = maxOf(frame.width, frame.height)
                val output = if (longest <= 1920) frame else {
                    val f = 1920f / longest
                    Bitmap.createScaledBitmap(frame, (frame.width * f).toInt().coerceAtLeast(1), (frame.height * f).toInt().coerceAtLeast(1), true).also { scaled = it }
                }
                val out = ByteArrayOutputStream()
                output.compress(Bitmap.CompressFormat.JPEG, 88, out)
                return out.toByteArray()
            } finally {
                scaled?.recycle()
                frame.recycle()
            }
        } catch (_: Exception) {
            return null
        } finally {
            try { retriever.release() } catch (_: Exception) {}
        }
    }
}
