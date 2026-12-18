package com.sphereticx.miusicx

import android.content.*
import android.graphics.BitmapFactory
import android.net.Uri
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import java.io.File
import java.util.UUID

class SongShareProvider : FileProvider()

internal object SongShare {
    private fun folder(c: Context) = File(c.cacheDir, "shared_audio")

    fun clean(c: Context) {
        val cutoff = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
        folder(c).listFiles()?.forEach { if (it.isFile && it.lastModified() < cutoff) it.delete() }
    }

    private fun artwork(c: Context, source: Uri): Uri? {
        val bytes = PlaybackArtwork.shareCover(c, source) ?: return null
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        val mime = options.outMimeType ?: return null
        if (!mime.startsWith("image/") || options.outWidth <= 0) return null
        val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: return null
        val file = File(folder(c).apply { mkdirs() }, "${UUID.randomUUID()}.$ext")
        try {
            file.writeBytes(bytes)
            return FileProvider.getUriForFile(c, c.packageName+".share", file, "Miusicx.$ext")
        } catch (e: Exception) {
            file.delete()
            throw e
        }
    }

    fun prepare(c: Context, uri: Uri, call: MethodCall): Intent {
        clean(c)
        val sources = call.argument<List<String>>("uris")?.map { Uri.parse(it) } ?: listOf(uri)
        require(sources.isNotEmpty() && sources.all { it.scheme == "content" })
        val mode = call.argument<String>("mode") ?: "audio"
        require(mode in listOf("audio","info","both"))
        val streams = arrayListOf<Uri>()
        if (mode != "audio") {
            for (source in sources) {
                runCatching { artwork(c,source) }.getOrNull()?.let { streams.add(it) }
            }
        }
        val images = streams.size
        if (mode != "info") streams.addAll(sources)
        val multiple = streams.size > 1
        val mime = when {
            streams.isEmpty() -> "text/plain"
            images > 0 && images < streams.size -> "*/*"
            multiple -> if (images > 0) "image/*" else "audio/*"
            images > 0 -> c.contentResolver.getType(streams.first()) ?: "image/*"
            else -> c.contentResolver.getType(uri)?.takeIf { it.startsWith("audio/") || it == "application/ogg" }
                ?: MimeTypeMap.getSingleton().getMimeTypeFromExtension(uri.lastPathSegment.orEmpty().substringAfterLast('.').lowercase())
                    ?.takeIf { it.startsWith("audio/") } ?: "audio/*"
        }
        return Intent(if (multiple) Intent.ACTION_SEND_MULTIPLE else Intent.ACTION_SEND).apply {
            type = mime
            if (mode != "audio") putExtra(Intent.EXTRA_TEXT, requireNotNull(call.argument<String>("text")))
            if (streams.isNotEmpty()) {
                if (multiple) putParcelableArrayListExtra(Intent.EXTRA_STREAM, streams)
                else putExtra(Intent.EXTRA_STREAM, streams.first())
                clipData = ClipData.newUri(c.contentResolver,"Miusicx",streams.first()).also { clip ->
                    streams.drop(1).forEach { clip.addItem(ClipData.Item(it)) }
                }
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        }
    }
}
