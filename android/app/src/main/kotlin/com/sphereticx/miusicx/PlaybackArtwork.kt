package com.sphereticx.miusicx

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.provider.DocumentsContract.Document
import android.provider.DocumentsContract
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.Future

internal class PlaybackArtwork(
    private val context: Context,
    private val main: Handler,
    private val onAvailable: () -> Unit,
) {
    private val executor = Executors.newSingleThreadExecutor()
    private var task: Future<*>? = null
    private var preloadTask: Future<*>? = null
    private var nextUri: Uri? = null
    private val warmNext = Runnable {
        val source = nextUri ?: return@Runnable
        preloadTask = executor.submit {
            runCatching { cover(context, source, PLAYER_SIDE) }
        }
    }
    private var selection = 0L
    private var uri: Uri? = null
    private var image: Artwork? = null

    var pending = false
        private set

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

    fun select(source: Uri?, temporary: Boolean = false, embedded: ByteArray? = null) {
        if (uri == source) return
        preload(null)
        uri = source
        image = null
        pending = source != null && (!temporary || embedded != null)
        val request = ++selection
        task?.cancel(true)
        task = if (source == null || !pending) null else executor.submit {
            val decoded = runCatching {
                val stamp = if (temporary) ArtworkStamp(0, -1) else readStamp(context, source) ?: ArtworkStamp(0, -1)
                val player = if (temporary) {
                    embedded?.let { detailedThumbnail(it, PLAYER_SIDE) }?.let { CachedArtwork(it, null, readPalette(it)) }
                } else cover(context, source, PLAYER_SIDE, stamp)
                val small = player?.bytes?.let { large ->
                    val bytes = if (!temporary && stamp.reliable) cover(context, source, SESSION_SIDE, stamp)?.bytes
                        else detailedThumbnail(large, SESSION_SIDE)
                    bytes?.let { data ->
                        BitmapFactory.decodeByteArray(data, 0, data.size)?.let { Thumbnail(it, data) }
                    }
                }
                Artwork(player?.bytes, small, player?.palette.orEmpty(), player?.year)
            }.getOrNull()
            main.post {
                if (selection == request) {
                    pending = false
                    image = decoded
                    onAvailable()
                }
            }
        }
    }

    fun preload(source: Uri?) {
        if (source == nextUri) return
        nextUri = source
        main.removeCallbacks(warmNext)
        preloadTask?.cancel(true)
        if (source != null && source != uri) main.postDelayed(warmNext, 850L)
    }

    fun close() {
        select(null)
        preload(null)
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
        private const val LIST_SIDE = 192
        private const val SESSION_SIDE = 320
        private const val DETAIL_SIDE = 640
        private const val PLAYER_SIDE = 1200
        private val variants = listOf(LIST_SIDE, SESSION_SIDE, DETAIL_SIDE, PLAYER_SIDE)

        fun embeddedYear(retriever: MediaMetadataRetriever): Int? =
            sequenceOf(MediaMetadataRetriever.METADATA_KEY_YEAR, MediaMetadataRetriever.METADATA_KEY_DATE)
                .mapNotNull { key -> retriever.extractMetadata(key)?.trim()?.take(4)?.toIntOrNull() }
                .firstOrNull { it in 1000..9999 }

        fun shareCover(context: Context, source: Uri): ByteArray? =
            runCatching { withRetriever(context, source) { it.embeddedPicture } }.getOrNull()
                ?: cover(context, source, PLAYER_SIDE)?.bytes

        fun listThumbnail(context: Context, source: Uri, sharp: Boolean, stamp: ArtworkStamp?): ByteArray? =
            cover(context, source, if (sharp) DETAIL_SIDE else LIST_SIDE, stamp)?.bytes

        private fun cover(
            context: Context, source: Uri, side: Int, stampHint: ArtworkStamp? = null,
        ): CachedArtwork? {
            if (Thread.currentThread().isInterrupted || !hasReadGrant(context, source)) return null
            val cache = ArtworkDiskCache.of(context)
            SongFiles.artVersion(context,source)?.let { version ->
                val custom = ResourceCache.digest("custom:$version")
                cache.read(custom, side)?.let { return it }
                SongFiles.cover(context,source)?.let { data ->
                    val bytes = detailedThumbnail(data,side) ?: return null
                    val image = CachedArtwork(bytes,null,if(side==PLAYER_SIDE) readPalette(bytes) else emptyList())
                    if (version == SongFiles.artVersion(context,source)) cache.write(custom,side,image)
                    return image
                }
            }
            val stamp = stampHint ?: readStamp(context, source)
            val key = stamp?.takeIf { it.reliable }?.let { cache.key(source, it) }
            if (key != null) {
                cache.read(key, side)?.let { return it }
                for (size in variants.filter { it > side }) {
                    val larger = cache.read(key, size) ?: continue
                    val bytes = larger.bytes?.let { detailedThumbnail(it, side) }
                    if (larger.bytes != null && bytes == null) continue
                    val image = CachedArtwork(bytes, larger.year)
                    cache.write(key, side, image)
                    return image
                }
                cache.read(key, 0)?.let { return it }
            }

            val image = withRetriever(context, source) { retriever ->
                val embedded = retriever.embeddedPicture
                val bytes = embedded?.let { detailedThumbnail(it, side) }
                if (embedded != null && bytes == null) return@withRetriever null
                CachedArtwork(bytes, embeddedYear(retriever),
                    if (side == PLAYER_SIDE && bytes != null) readPalette(bytes) else emptyList())
            } ?: return null
            if (key != null && !Thread.currentThread().isInterrupted) cache.write(key, if (image.bytes == null) 0 else side, image)
            return image
        }

        private fun readStamp(context: Context, source: Uri): ArtworkStamp? = runCatching {
            context.contentResolver.query(
                source, arrayOf(Document.COLUMN_LAST_MODIFIED, Document.COLUMN_SIZE), null, null, null,
            )?.use {
                if (!it.moveToFirst()) return@use null
                val modified = it.getColumnIndex(Document.COLUMN_LAST_MODIFIED)
                val size = it.getColumnIndex(Document.COLUMN_SIZE)
                if (modified < 0 || size < 0 || it.isNull(modified) || it.isNull(size)) null
                else ArtworkStamp(it.getLong(modified), it.getLong(size))
            }
        }.getOrNull()

        private fun hasReadGrant(context: Context, source: Uri): Boolean {
            if (source.scheme != "content" || !DocumentsContract.isTreeUri(source)) return false
            val authority = source.authority ?: return false
            val tree = DocumentsContract.buildTreeDocumentUri(authority, DocumentsContract.getTreeDocumentId(source))
            return context.contentResolver.persistedUriPermissions.any { it.isReadPermission && it.uri == tree }
        }

        @Suppress("DEPRECATION")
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
                val format = if (resized.hasAlpha()) Bitmap.CompressFormat.WEBP else Bitmap.CompressFormat.JPEG
                if (resized.compress(format, 92, bytes)) bytes.toByteArray() else null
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
            val retriever = MediaMetadataRetriever()
            return try {
                retriever.setDataSource(context, source)
                read(retriever)
            } finally {
                runCatching { retriever.release() }
            }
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
