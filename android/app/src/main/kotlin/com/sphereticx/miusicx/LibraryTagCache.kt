package com.sphereticx.miusicx

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Rebuildable index, confined to the SAF worker. Folder grants are checked by the scanner. */
internal class LibraryTagCache(context: Context) {
    private val file = AtomicFile(File(context.cacheDir, "library_tags_v2.json"))
    private val entries = HashMap<String, Entry>()
    private var loaded = false
    private var dirty = false

    private data class Entry(val modified: Long, val size: Long, val tags: Map<String, Any?>)

    fun read(id: String, modified: Long, size: Long): Map<String, Any?>? =
        entries[id]?.takeIf { modified > 0 && size >= 0 && it.modified == modified && it.size == size }?.tags

    fun add(id: String, modified: Long, size: Long, tags: Map<String, Any?>) {
        if (modified <= 0 || size < 0 || tags.isEmpty()) return
        if (entries.size >= MAX_ENTRIES && id !in entries) return
        entries[id] = Entry(modified, size, tags)
        dirty = true
    }

    fun load() {
        if (loaded) return
        loaded = true
        runCatching {
            val stored = JSONArray(file.readFully().toString(Charsets.UTF_8))
            for (index in 0 until minOf(stored.length(), MAX_ENTRIES)) {
                val row = stored.getJSONObject(index)
                val tags = row.getJSONObject("tags")
                entries.put(
                    row.getString("id"),
                    Entry(
                        row.getLong("modified"), row.getLong("size"),
                        tags.keys().asSequence().associateWith { if (tags.isNull(it)) null else tags.get(it) },
                    ),
                )
            }
        }.onFailure { error ->
            entries.clear()
            if (error !is java.io.FileNotFoundException) android.util.Log.w("Miusicx", "Tag index unreadable: ${error.javaClass.simpleName}")
        }
    }

    fun retain(ids: Set<String>) {
        if (entries.keys.retainAll(ids)) dirty = true
    }

    fun save() {
        if (!dirty) return
        runCatching {
            val stream = file.startWrite()
            try {
                val writer = stream.bufferedWriter()
                writer.write("[")
                var first = true
                for ((id, entry) in entries) {
                    if (!first) writer.write(",")
                    first = false
                    writer.write(JSONObject().put("id", id).put("modified", entry.modified)
                        .put("size", entry.size).put("tags", JSONObject(entry.tags)).toString())
                }
                writer.write("]")
                writer.flush()
                file.finishWrite(stream)
                dirty = false
            } catch (error: Exception) {
                file.failWrite(stream)
                throw error
            }
        }.onFailure { android.util.Log.w("Miusicx", "Tag index write failed: ${it.javaClass.simpleName}") }
    }

    private companion object {
        const val MAX_ENTRIES = 20000
    }
}
