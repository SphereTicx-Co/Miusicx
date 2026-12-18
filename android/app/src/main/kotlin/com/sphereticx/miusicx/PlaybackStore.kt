package com.sphereticx.miusicx

import android.content.Context
import android.net.Uri
import android.os.SystemClock
import android.provider.DocumentsContract
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

internal data class PlaybackTrack(
    val uri: Uri,
    val tree: Uri,
    val title: String?,
    val artist: String?,
    val album: String?,
    val year: Int?,
    val duration: Int,
) {
    companion object {
        fun from(values: Map<String, String?>): PlaybackTrack {
            val uri = Uri.parse(requireNotNull(values["uri"]))
            require(uri.scheme == "content" && DocumentsContract.isTreeUri(uri))
            DocumentsContract.getDocumentId(uri) // Reject a bare tree before publishing a track.
            val tree = DocumentsContract.buildTreeDocumentUri(
                requireNotNull(uri.authority), DocumentsContract.getTreeDocumentId(uri),
            )
            return PlaybackTrack(
                uri, tree, values["title"], values["artist"], values["album"], values["year"]?.toIntOrNull(),
                values["durationMs"]?.toIntOrNull()?.coerceAtLeast(0) ?: 0,
            )
        }
    }

    fun encode() = JSONObject()
        .put("uri", uri.toString())
        .put("title", title)
        .put("artist", artist)
        .put("album", album)
        .put("year", year?.toString())
        .put("durationMs", duration.toString())
}

internal class PlaybackStore(private val context: Context, private val id: String = "main") {
    private val suffix = if (id == "main") "" else "_$id"
    private val preferences = context.getSharedPreferences("playback$suffix", Context.MODE_PRIVATE)
    private val progress = context.getSharedPreferences("playback_progress$suffix", Context.MODE_PRIVATE)

    fun clear() {
        preferences.edit().clear().apply()
        progress.edit().clear().apply()
    }

    var session = UUID.randomUUID().toString()
    private var writtenSession: String? = null
    private var generation: String? = null
    private var writtenTracks: List<PlaybackTrack>? = null
    private var writtenOrder: List<Int>? = null
    private var writtenIndex = -2
    private var writtenPosition = -1
    private var writtenMode: RepeatMode? = null
    private var writtenShuffle: Boolean? = null
    private var lastPositionSave = 0L

    data class Saved(
        val tracks: List<PlaybackTrack>,
        val order: List<Int>,
        val shuffled: Boolean,
        val repeat: RepeatMode,
        val index: Int,
        val position: Int,
        val history: List<Int>,
        val branch: Int?,
        val discarded: List<Int>,
        val manual: List<Int>,
    )

    fun read(grants: Set<Uri>): Saved? = runCatching {
        val encoded = JSONArray(preferences.getString("queue", "[]"))
        val remaining = linkedMapOf<Int, PlaybackTrack>()
        for (index in 0 until encoded.length()) {
            val track = encoded.getJSONObject(index)
            val fields = listOf("uri", "title", "artist", "album", "year", "durationMs")
                .associateWith { key -> if (track.isNull(key)) null else track.getString(key) }
            val item = runCatching { PlaybackTrack.from(fields) }.getOrNull()
            if (item != null && item.tree in grants) remaining[index] = item
        }

        val shuffled = preferences.getBoolean("shuffle", false)
        val repeat = RepeatMode.entries.firstOrNull { it.name == preferences.getString("repeat", null) }
            ?: RepeatMode.OFF
        val indexMap = remaining.keys.withIndex().associate { (index, original) -> original to index }
        val stored = JSONArray(preferences.getString("order", "[]"))
        val restored = (0 until stored.length()).mapNotNull { indexMap[stored.getInt(it)] }.distinct()
        val order = if (restored.size == remaining.size) restored else remaining.values.indices.toList()
        val active = indexMap[preferences.getInt("active", -1)]
        val basePosition = preferences.getInt("position", 0)
        val savedGeneration = preferences.getString("generation", null)
        val position = if (savedGeneration != null && progress.getString("generation", null) == savedGeneration) {
            progress.getInt("position", basePosition)
        } else basePosition
        fun mapped(key: String): List<Int> {
            val array = JSONArray(preferences.getString(key, "[]"))
            return (0 until array.length()).mapNotNull { indexMap[array.optInt(it, -1)] }
        }
        if (active != null) session = preferences.getString("session", null) ?: session
        Saved(
            remaining.values.toList(), order, shuffled, repeat,
            active ?: (order.firstOrNull() ?: -1),
            if (active == null) 0 else position.coerceAtLeast(0),
            mapped("history"), indexMap[preferences.getInt("branch", -1)], mapped("discarded"), mapped("manual"),
        )
    }.getOrNull()

    fun save(
        tracks: List<PlaybackTrack>, order: PlaybackOrder, index: Int, position: Int,
        timingOnly: Boolean = false, synchronous: Boolean = false,
    ) {
        val now = SystemClock.elapsedRealtime()
        if (timingOnly && now - lastPositionSave < CHECKPOINT_MS) return
        val queueChanged = tracks !== writtenTracks
        val orderChanged = order.indices !== writtenOrder
        if (session == writtenSession && !queueChanged && !orderChanged && index == writtenIndex &&
            order.repeat == writtenMode && order.shuffled == writtenShuffle
        ) {
            if (position == writtenPosition && !synchronous) return
            // SharedPreferences serializes its entire XML file on each disk write.
            val checkpoint = progress.edit().putString("generation", generation).putInt("position", position)
            if (synchronous) checkpoint.commit() else checkpoint.apply()
            writtenPosition = position
            lastPositionSave = now
            return
        }

        // Publish the new queue state and its fallback position atomically. A checkpoint
        // for another active track or a partially persisted update must never override it.
        generation = UUID.randomUUID().toString()
        val edit = preferences.edit().putString("session",session)
            .putString("generation", generation)
            .putInt("active", index)
            .putInt("position", position)
            .putString("repeat", order.repeat.name)
            .putBoolean("shuffle", order.shuffled)
        if (queueChanged) edit.putString("queue", JSONArray(tracks.map { it.encode() }).toString())
        if (orderChanged || index != writtenIndex) {
            if (orderChanged) edit.putString("order", JSONArray(order.indices).toString())
            edit.putString("history", JSONArray(order.history).toString())
                .putString("manual", JSONArray(order.manual).toString())
                .putInt("branch", order.branch ?: -1)
                .putString("discarded", JSONArray(order.discarded).toString())
        }
        if (synchronous) edit.commit() else edit.apply()
        writtenSession = session
        writtenTracks = tracks
        writtenOrder = order.indices
        writtenIndex = index
        writtenPosition = position
        writtenMode = order.repeat
        writtenShuffle = order.shuffled
        lastPositionSave = now
    }

    private companion object {
        const val CHECKPOINT_MS = 5_000L
    }
}

internal class QueueDirectory(private val context: Context) {
    private val prefs = context.getSharedPreferences("queue_names", Context.MODE_PRIVATE)
    val names = linkedMapOf<String, String>()
    var active = prefs.getString("current", "main") ?: "main"
        private set

    init {
        val saved = JSONObject(prefs.getString("names", "{}"))
        saved.keys().forEach { names[it] = saved.getString(it) }
        if (names.isEmpty()) names["main"] = "Principal"
        if (active !in names) active = names.keys.first()
    }

    fun update(action: String, id: String, name: String) {
        when (action) {
            "select" -> if (id in names) active = id
            "rename", "create" -> if (name.isNotBlank() && (action == "create" || id in names)) names[id] = name
            "delete" -> if (id != active && names.remove(id) != null) {
                persist()
                PlaybackStore(context, id).clear()
                return
            }
        }
        persist()
    }

    private fun persist() {
        check(prefs.edit().putString("current", active).putString("names", JSONObject(names as Map<*, *>).toString()).commit())
    }
}
