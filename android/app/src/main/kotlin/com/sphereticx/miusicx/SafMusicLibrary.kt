package com.sphereticx.miusicx

import android.content.Context
import android.content.Intent
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.CancellationSignal
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.util.Locale

internal class SafMusicLibrary(
    private val context: Context,
    private val cancellation: CancellationSignal,
) {
    private val app=context.applicationContext
    private val resolver = context.contentResolver
    private val preferences = context.getSharedPreferences("music_library", Context.MODE_PRIVATE)
    private val folderKey = "saf_folders"
    private val readFlag = Intent.FLAG_GRANT_READ_URI_PERMISSION
    private val metadata = LibraryTagCache(context)
    private data class Stamp(
        val root: Uri, val path: List<String>, val name: String?, val modified: Long, val size: Long,
    )

    // Confined to MusicLibraryChannel's serial worker. Only advance after a successful scan.
    private var index: Map<String, Stamp> = emptyMap()
    private var revision = 0

    fun activity() = LibraryActivityStore.of(context).snapshot(index.keys)

    private fun selectedFolders() = preferences.getStringSet(folderKey, emptySet()).orEmpty()

    private fun readableTrees() = resolver.persistedUriPermissions
        .filter { it.isReadPermission }
        .map { it.uri }
        .toSet()

    fun add(tree: Uri) {
        val alreadyGranted = tree in readableTrees()
        resolver.takePersistableUriPermission(tree, readFlag)
        val saved = preferences.edit().putStringSet(folderKey, selectedFolders() + tree.toString()).commit()
        if (!saved && !alreadyGranted) resolver.releasePersistableUriPermission(tree, readFlag)
        check(saved)
    }

    fun remove(value: String) {
        val selected = selectedFolders()
        if (value !in selected) return
        val uri = Uri.parse(value)
        if (uri in readableTrees()) resolver.releasePersistableUriPermission(uri, readFlag)
        check(preferences.edit().putStringSet(folderKey, selected - value).commit())
    }

    fun scan(previous: Int? = null): Map<String, Any> {
        metadata.load()
        val incremental = previous != null && previous == revision && revision != 0
        val next = HashMap<String, Stamp>()
        val readable = readableTrees()
        val tracks = linkedMapOf<String, Map<String, Any?>>()
        val folders = selectedFolders().sorted().map { selected ->
            cancellation.throwIfCanceled()
            val tree = Uri.parse(selected)
            val root = DocumentsContract.getTreeDocumentId(tree)
            var name = root.substringAfterLast('/').substringAfterLast(':').ifBlank { root }
            var status = "unavailable"
            if (tree in readable) {
                try {
                    name = folderName(tree, root) ?: name
                    status = if (scanTree(tree, root, tracks, next, incremental)) "ready" else "partial"
                } catch (_: Exception) {
                    cancellation.throwIfCanceled()
                }
            }
            mapOf("uri" to selected, "name" to name, "status" to status)
        }
        val complete = folders.all { it["status"] == "ready" }
        // Never interpret a provider failure as a deletion during pull-to-refresh.
        if (previous != null && !complete) throw SecurityException()
        val removed = if (incremental) index.keys.filterNot(next::containsKey) else emptyList()
        val added = if (incremental) next.keys.filterNot(index::containsKey).toSet() else next.keys
        val activity = if (incremental && removed.isEmpty() && added.isEmpty()) {
            null
        } else {
            val store = LibraryActivityStore.of(context)
            if (incremental) store.scanSnapshot(added, complete = false, removed = removed)
            else if (previous != null) store.scanSnapshot(next.keys, complete)
            else runCatching { store.scanSnapshot(next.keys, complete) }.getOrNull()
        }
        if (complete) metadata.retain(next.keys)
        index = next
        revision++
        return buildMap {
            put("revision", revision)
            put("folders", folders)
            if (incremental) put("removed", removed)
            if (activity != null) put("activity", activity)
            put("tracks", tracks.values.map { (it["title"] as? String).orEmpty().lowercase(Locale.ROOT) to it }
                .sortedBy { it.first }.map { it.second })
        }
    }

    fun saveTagCache() = metadata.save()

    private fun folderName(tree: Uri, root: String): String? {
        val uri = DocumentsContract.buildDocumentUriUsingTree(tree, root)
        return checkNotNull(resolver.query(uri, arrayOf(Document.COLUMN_DISPLAY_NAME), null, null, null, cancellation))
            .use { cursor ->
                check(cursor.moveToFirst())
                cursor.getString(0)
            }
    }

    private fun scanTree(
        tree: Uri, root: String, tracks: MutableMap<String, Map<String, Any?>>,
        next: MutableMap<String, Stamp>, incremental: Boolean,
    ): Boolean {
        val pending = ArrayDeque<Pair<String, List<String>>>()
        pending.add(root to emptyList())
        val visited = hashSetOf<String>()
        var complete = true

        while (pending.isNotEmpty()) {
            cancellation.throwIfCanceled()
            val (parent, path) = pending.removeLast()
            if (!visited.add(parent)) continue
            val children = try {
                readChildren(tree, parent)
            } catch (error: Exception) {
                cancellation.throwIfCanceled()
                if (parent == root) throw error
                complete = false
                continue
            }
            for (child in children) {
                cancellation.throwIfCanceled()
                if (child.mime == Document.MIME_TYPE_DIR) {
                    pending.add(child.id to (path + listOf(child.id, child.name ?: child.id)))
                } else if (child.isAudio && !child.isVirtual) {
                    // Document IDs identify files across overlapping grants from the same provider.
                    val id = DocumentsContract.buildDocumentUri(requireNotNull(tree.authority), child.id).toString()
                    if (id in next) continue
                    val stamp = Stamp(tree, path, child.name, child.modified, child.size)
                    if (incremental && stamp == index[id] && metadata.read(id, child.modified, child.size) != null) {
                        next[id] = stamp
                        continue
                    }
                    val uri = DocumentsContract.buildDocumentUriUsingTree(tree, child.id)
                    try {
                        tracks[id] = readTrack(id, uri, child) + mapOf(
                            "root" to tree.toString(), "path" to path,
                        )
                        next[id] = stamp
                    } catch (_: SecurityException) {
                        complete = false
                    }
                }
            }
        }
        return complete
    }

    private fun readChildren(tree: Uri, parent: String): List<Child> {
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parent)
        val columns = arrayOf(
            Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
            Document.COLUMN_FLAGS, Document.COLUMN_LAST_MODIFIED, Document.COLUMN_SIZE,
        )
        return checkNotNull(resolver.query(uri, columns, null, null, null, cancellation)).use { cursor ->
            val id = cursor.getColumnIndexOrThrow(Document.COLUMN_DOCUMENT_ID)
            val name = cursor.getColumnIndexOrThrow(Document.COLUMN_DISPLAY_NAME)
            val mime = cursor.getColumnIndexOrThrow(Document.COLUMN_MIME_TYPE)
            val flags = cursor.getColumnIndexOrThrow(Document.COLUMN_FLAGS)
            val modified = cursor.getColumnIndex(Document.COLUMN_LAST_MODIFIED)
            val size = cursor.getColumnIndex(Document.COLUMN_SIZE)
            buildList {
                while (cursor.moveToNext()) {
                    add(Child(
                        cursor.getString(id), cursor.getString(name), cursor.getString(mime), cursor.getInt(flags),
                        if (modified >= 0 && !cursor.isNull(modified)) cursor.getLong(modified) else 0,
                        if (size >= 0 && !cursor.isNull(size)) cursor.getLong(size) else -1,
                    ))
                }
            }
        }
    }

    private fun readTrack(id: String, uri: Uri, child: Child): Map<String, Any?> {
        val tags = metadata.read(id, child.modified, child.size) ?: readTags(uri).also {
            metadata.add(id, child.modified, child.size, it)
        }
        return SongFiles.tags(app,uri,tags + mapOf(
            "id" to id,
            "uri" to uri.toString(),
            "artVersion" to SongFiles.artVersion(app,uri),
            "modified" to child.modified,
            "size" to child.size,
            "title" to (tags["title"] ?: child.name?.substringBeforeLast('.')),
        ))
    }

    private fun readTags(uri: Uri): Map<String, Any?> {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(context, uri)
            tags(retriever)
        } catch (error: SecurityException) {
            throw error
        } catch (_: RuntimeException) {
            emptyMap()
        } finally {
            runCatching { retriever.release() }
        }
    }

    private data class Child(
        val id: String, val name: String?, val mime: String?, val flags: Int, val modified: Long, val size: Long,
    ) {
        val isVirtual get() = (flags and Document.FLAG_VIRTUAL_DOCUMENT) != 0
        val isAudio get() = mime?.startsWith("audio/") == true ||
            name?.substringAfterLast('.', "")?.lowercase(Locale.ROOT) in audioExtensions
    }

    companion object {
        fun tags(retriever: MediaMetadataRetriever): Map<String, Any?> {
            fun tag(key: Int) = retriever.extractMetadata(key)?.trim()?.takeIf { it.isNotEmpty() }
            return mapOf(
                "title" to tag(MediaMetadataRetriever.METADATA_KEY_TITLE),
                "artist" to tag(MediaMetadataRetriever.METADATA_KEY_ARTIST),
                "album" to tag(MediaMetadataRetriever.METADATA_KEY_ALBUM),
                "genre" to tag(MediaMetadataRetriever.METADATA_KEY_GENRE),
                "year" to PlaybackArtwork.embeddedYear(retriever),
                "albumArtist" to tag(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST),
                "trackNumber" to tag(MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER)?.substringBefore('/')?.toIntOrNull(),
                "discNumber" to tag(MediaMetadataRetriever.METADATA_KEY_DISC_NUMBER)?.substringBefore('/')?.toIntOrNull(),
                "durationMs" to tag(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull(),
            )
        }

        private val audioExtensions = setOf("aac", "aif", "aiff", "alac", "amr", "flac", "m4a", "mp3", "oga", "ogg", "opus", "wav", "wma")
    }
}
