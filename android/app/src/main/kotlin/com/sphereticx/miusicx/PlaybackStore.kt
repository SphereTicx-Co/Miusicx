package com.sphereticx.miusicx

import android.content.Context
import android.net.Uri
import android.os.SystemClock
import android.provider.DocumentsContract
import org.json.JSONArray
import org.json.JSONObject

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

internal class PlaybackStore(context: Context) {
    private val preferences = context.getSharedPreferences("playback", Context.MODE_PRIVATE)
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
        val order = if (shuffled && restored.size == remaining.size) restored else remaining.values.indices.toList()
        val active = indexMap[preferences.getInt("active", -1)]
        Saved(
            remaining.values.toList(), order, shuffled, repeat,
            active ?: (order.firstOrNull() ?: -1),
            if (active == null) 0 else preferences.getInt("position", 0).coerceAtLeast(0),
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
        if (!synchronous && !queueChanged && !orderChanged && index == writtenIndex &&
            position == writtenPosition && order.repeat == writtenMode && order.shuffled == writtenShuffle
        ) return

        val edit = preferences.edit()
            .putInt("active", index)
            .putInt("position", position)
            .putString("repeat", order.repeat.name)
            .putBoolean("shuffle", order.shuffled)
        if (queueChanged) edit.putString("queue", JSONArray(tracks.map { it.encode() }).toString())
        if (orderChanged) edit.putString("order", JSONArray(order.indices).toString())
        if (synchronous) edit.commit() else edit.apply()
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
