package com.sphereticx.miusicx

import android.content.Context
import android.util.AtomicFile
import android.util.LruCache
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Rebuildable index, confined to the SAF worker. Folder grants are checked by the scanner. */
internal class LibraryTagCache(context: Context) {
    private val file = AtomicFile(File(context.cacheDir, "library_tags_v1.json"))
    private val entries = LruCache<String, Entry>(4096)
    private var loaded = false
    private var dirty = false

    private data class Entry(val modified: Long, val size: Long, val tags: Map<String, Any?>)

    fun read(id: String, modified: Long, size: Long): Map<String, Any?>? =
        entries.get(id)?.takeIf { modified > 0 && size >= 0 && it.modified == modified && it.size == size }?.tags

    fun add(id: String, modified: Long, size: Long, tags: Map<String, Any?>) {
        if (modified <= 0 || size < 0 || tags.isEmpty()) return
        entries.put(id, Entry(modified, size, tags))
        dirty = true
    }

    fun load() {
        if (loaded) return
        loaded = true
        runCatching {
            val stored = JSONArray(file.readFully().toString(Charsets.UTF_8))
            for (index in 0 until stored.length()) {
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
        }.onFailure { entries.evictAll() }
    }

    fun retain(ids: Set<String>) {
        for (id in entries.snapshot().keys) {
            if (id !in ids) {
                entries.remove(id)
                dirty = true
            }
        }
    }

    fun save() {
        if (!dirty) return
        val rows = JSONArray()
        for ((id, entry) in entries.snapshot()) {
            rows.put(JSONObject().put("id", id).put("modified", entry.modified)
                .put("size", entry.size).put("tags", JSONObject(entry.tags)))
        }
        runCatching {
            val stream = file.startWrite()
            try {
                stream.write(rows.toString().toByteArray(Charsets.UTF_8))
                file.finishWrite(stream)
                dirty = false
            } catch (error: Exception) {
                file.failWrite(stream)
                throw error
            }
        }
    }
}
