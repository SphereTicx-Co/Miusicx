package com.sphereticx.miusicx

import android.content.Context
import android.content.res.AssetFileDescriptor
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File

internal object TemporaryAudio {
    fun open(context: Context, uri: Uri): AssetFileDescriptor {
        // Never treat a sender-supplied path as permission to read private app files.
        val source = when (uri.scheme) {
            "content" -> {
                require(!uri.authority.isNullOrBlank() && uri.userInfo == null &&
                    uri.authority != "${context.packageName}.share")
                uri
            }
            "file" -> {
                require(uri.authority.isNullOrEmpty())
                val file = File(requireNotNull(uri.path)).canonicalFile
                require(file.path.startsWith("/storage/") && !file.path.contains("/Android/") && file.isFile)
                Uri.fromFile(file)
            }
            else -> throw SecurityException()
        }
        return requireNotNull(context.contentResolver.openAssetFileDescriptor(source, "r"))
    }

    fun describe(context: Context, uri: Uri, source: AssetFileDescriptor, token: Uri): PlaybackSnapshot {
        val retriever = MediaMetadataRetriever()
        return try {
            if (source.declaredLength < 0) retriever.setDataSource(source.fileDescriptor)
            else retriever.setDataSource(source.fileDescriptor, source.startOffset, source.declaredLength)
            require(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO) != "yes" &&
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes")
            val tags = SafMusicLibrary.tags(retriever)
            val name = tags["title"] as? String ?: runCatching {
                if (uri.scheme == "file") uri.lastPathSegment else
                    context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                        ?.use { if (it.moveToFirst()) it.getString(0) else null }
            }.getOrNull()?.substringBeforeLast('.')
            PlaybackSnapshot(
                temporary = true, uri = token, title = name ?: "Archivo de audio",
                artist = tags["artist"] as? String, album = tags["album"] as? String,
                year = tags["year"] as? Int, duration = (tags["durationMs"] as? Long)?.toInt() ?: 0,
                embedded = runCatching { retriever.embeddedPicture }.getOrNull(),
            )
        } finally {
            runCatching { retriever.release() }
        }
    }
}
