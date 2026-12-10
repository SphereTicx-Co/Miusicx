package com.sphereticx.miusicx

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.provider.DocumentsContract
import android.util.LruCache
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.zip.CRC32

internal class PlaybackArtwork(
    private val context: Context,
    private val main: Handler,
    private val onAvailable: () -> Unit,
) {
    private val executor = Executors.newSingleThreadExecutor()
    private val paletteCache = LruCache<Pair<Int, Long>, List<Int>>(32)
    private var task: Future<*>? = null
    private var selection = 0L
    private var uri: Uri? = null
    private var image: Artwork? = null

    val bitmap get() = image?.thumbnail?.bitmap
    val year get() = image?.year
    val originalAvailable get() = image?.original != null

    fun reply(source: String?, original: Boolean, send: (Any?) -> Unit) {
        // Capture the current selection on the main thread. Encoding the immutable
        // bytes in Flutter's method envelope can then run on the artwork worker.
        val current = image?.takeIf { uri?.toString() == source }
        val value = if (original) {
            current?.original?.let { mapOf("bytes" to it, "colors" to current.palette) }
        } else current?.thumbnail?.bytes
        if (value == null) send(null) else executor.execute { send(value) }
    }

    fun select(source: Uri?) {
        if (uri == source) return
        uri = source
        image = null
        val request = ++selection
        task?.cancel(true)
        task = if (source == null) null else executor.submit {
            val decoded = runCatching {
                withRetriever(context, source) { retriever ->
                    val original = retriever.embeddedPicture
                    val year = embeddedYear(retriever)
                    val colors = if (original == null) emptyList() else {
                        val key = original.size to CRC32().apply { update(original) }.value
                        paletteCache.get(key) ?: readPalette(original).also { paletteCache.put(key, it) }
                    }
                    Artwork(original, original?.let { thumbnail(it, 320) }, colors, year)
                }
            }.getOrNull()
            main.post {
                if (selection == request && decoded != null) {
                    image = decoded
                    onAvailable()
                }
            }
        }
    }

    fun close() {
        select(null)
        paletteCache.evictAll()
        executor.shutdownNow()
    }

    private data class Thumbnail(val bitmap: Bitmap, val bytes: ByteArray)
    private data class Artwork(
        val original: ByteArray?,
        val thumbnail: Thumbnail?,
        val palette: List<Int>,
        val year: Int?,
    )

    companion object {
        private const val MAX_THUMBNAIL_SOURCE_BYTES = 8 * 1024 * 1024

        fun embeddedYear(retriever: MediaMetadataRetriever): Int? =
            sequenceOf(MediaMetadataRetriever.METADATA_KEY_YEAR, MediaMetadataRetriever.METADATA_KEY_DATE)
                .mapNotNull { key -> retriever.extractMetadata(key)?.trim()?.take(4)?.toIntOrNull() }
                .firstOrNull { it in 1000..9999 }

        fun listThumbnail(context: Context, source: Uri, sharp: Boolean): ByteArray? =
            withRetriever(context, source) { retriever ->
                val picture = retriever.embeddedPicture ?: return@withRetriever null
                detailedThumbnail(picture, if (sharp) 640 else 192)
            }

        private fun detailedThumbnail(data: ByteArray, target: Int): ByteArray? {
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(data, 0, data.size, options)
            val largest = maxOf(options.outWidth, options.outHeight)
            if (largest <= 0) return null
            if (largest <= target && data.size <= 512 * 1024) return data
            while (largest / options.inSampleSize.coerceAtLeast(1) >= target * 2) {
                options.inSampleSize = options.inSampleSize.coerceAtLeast(1) * 2
            }
            options.inJustDecodeBounds = false
            val decoded = BitmapFactory.decodeByteArray(data, 0, data.size, options) ?: return null
            val scale = minOf(1f, target.toFloat() / maxOf(decoded.width, decoded.height))
            val resized = Bitmap.createScaledBitmap(
                decoded, (decoded.width * scale).toInt().coerceAtLeast(1),
                (decoded.height * scale).toInt().coerceAtLeast(1), true,
            )
            return try {
                val bytes = ByteArrayOutputStream()
                if (resized.compress(Bitmap.CompressFormat.PNG, 100, bytes)) bytes.toByteArray() else null
            } finally {
                if (resized !== decoded) resized.recycle()
                decoded.recycle()
            }
        }

        private fun <T> withRetriever(
            context: Context,
            source: Uri,
            read: (MediaMetadataRetriever) -> T,
        ): T? {
            if (source.scheme != "content" || !DocumentsContract.isTreeUri(source)) return null
            val tree = DocumentsContract.buildTreeDocumentUri(
                requireNotNull(source.authority), DocumentsContract.getTreeDocumentId(source),
            )
            if (context.contentResolver.persistedUriPermissions.none { it.isReadPermission && it.uri == tree }) {
                return null
            }
            val retriever = MediaMetadataRetriever()
            return try {
                retriever.setDataSource(context, source)
                read(retriever)
            } finally {
                runCatching { retriever.release() }
            }
        }

        private fun thumbnail(data: ByteArray, side: Int): Thumbnail? {
            if (data.size > MAX_THUMBNAIL_SOURCE_BYTES) return null
            val decoded = decode(data, side) ?: return null
            val bytes = ByteArrayOutputStream()
            if (!decoded.compress(Bitmap.CompressFormat.PNG, 100, bytes)) return null
            return Thumbnail(decoded, bytes.toByteArray())
        }

        private fun decode(data: ByteArray, side: Int): Bitmap? {
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(data, 0, data.size, options)
            val largest = maxOf(options.outWidth, options.outHeight)
            if (largest <= 0) return null
            options.inSampleSize = 1
            while (largest / options.inSampleSize > side) options.inSampleSize *= 2
            options.inJustDecodeBounds = false
            return BitmapFactory.decodeByteArray(data, 0, data.size, options)
        }

        private fun readPalette(data: ByteArray): List<Int> {
            val sample = decode(data, 24) ?: return emptyList()
            val weights = FloatArray(13)
            val counts = IntArray(13)
            val reds = IntArray(13)
            val greens = IntArray(13)
            val blues = IntArray(13)
            val neutral = weights.lastIndex
            val hsv = FloatArray(3)
            try {
                for (y in 0 until sample.height) for (x in 0 until sample.width) {
                    val pixel = sample.getPixel(x, y)
                    if (Color.alpha(pixel) < 160) continue
                    Color.colorToHSV(pixel, hsv)
                    val bucket = if (hsv[1] < .18f || hsv[2] < .18f) neutral
                        else (hsv[0] / 30).toInt().coerceIn(0, 11)
                    val saturation = if (bucket == neutral) .20f else hsv[1]
                    weights[bucket] += .10f + saturation * hsv[2]
                    counts[bucket]++
                    reds[bucket] += Color.red(pixel)
                    greens[bucket] += Color.green(pixel)
                    blues[bucket] += Color.blue(pixel)
                }
            } finally {
                sample.recycle()
            }
            return weights.indices.filter { counts[it] > 0 }.sortedByDescending { weights[it] }
                .take(2).map { Color.rgb(reds[it] / counts[it], greens[it] / counts[it], blues[it] / counts[it]) }
        }
    }
}
