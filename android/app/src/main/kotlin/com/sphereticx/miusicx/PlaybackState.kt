package com.sphereticx.miusicx

import android.net.Uri
import java.util.Locale

internal enum class PlaybackStatus {
    IDLE, LOADING, PLAYING, PAUSED, STOPPED, COMPLETED, ERROR,
}

internal data class PlaybackSnapshot(
    val temporary: Boolean = false,
    val embedded: ByteArray? = null,
    val revision: Long = 0,
    val status: PlaybackStatus = PlaybackStatus.IDLE,
    val uri: Uri? = null,
    val nextArtworkUri: Uri? = null,
    val title: String? = null,
    val artist: String? = null,
    val album: String? = null,
    val year: Int? = null,
    val favorite: Boolean = false,
    val statisticsRevision: Long = 0,
    val activityRevision: Long = 0,
    val queueRevision: Int = 0,
    val index: Int = -1,
    val count: Int = 0,
    val canPrevious: Boolean = false,
    val canNext: Boolean = false,
    val repeat: RepeatMode = RepeatMode.OFF,
    val shuffled: Boolean = false,
    val sleepMs: Long = 0,
    val sleepSongs: Int = 0,
    val sleepFade: Int = 0,
    val position: Int = 0,
    val duration: Int = 0,
    val awaitingFocus: Boolean = false,
    val artworkPending: Boolean = false,
    val artworkAvailable: Boolean = false,
    val originalArtworkAvailable: Boolean = false,
    val error: String? = null,
) {
    fun toMessage() = mapOf(
        "temporary" to temporary,
        "status" to status.name.lowercase(Locale.ROOT),
        "title" to title,
        "artist" to artist,
        "album" to album,
        "year" to year,
        "favorite" to favorite,
        "activityRevision" to activityRevision,
        "queueRevision" to queueRevision,
        "trackUri" to uri?.toString(),
        "artworkPending" to artworkPending,
        "artworkAvailable" to artworkAvailable,
        "originalArtworkAvailable" to originalArtworkAvailable,
        "hasTrack" to (uri != null),
        "index" to index,
        "count" to count,
        "canPrevious" to canPrevious,
        "canNext" to canNext,
        "repeat" to repeat.name.lowercase(Locale.ROOT),
        "shuffled" to shuffled,
        "sleepMs" to sleepMs, "sleepSongs" to sleepSongs, "sleepFade" to sleepFade,
        "positionMs" to position,
        "durationMs" to duration,
        "awaitingFocus" to awaitingFocus,
        "error" to error,
    )
}

internal sealed interface PlaybackCommand {
    data class OpenAudio(val uri: Uri) : PlaybackCommand {
        val token: Uri = Uri.fromParts("temporary", java.util.UUID.randomUUID().toString(), null)
    }
    data class CloseTemporary(val token: String) : PlaybackCommand
    data class PlayQueue(
        val tracks: List<Map<String, String?>>,
        val index: Int,
        val shuffled: Boolean? = null,
    ) : PlaybackCommand
    data class PlayQueued(val slot: Int, val queueRevision: Int) : PlaybackCommand
    data class Append(val tracks: List<Map<String, String?>>, val next: Boolean = false) : PlaybackCommand
    data class Dynamic(val enabled: Boolean) : PlaybackCommand
    data object Refresh : PlaybackCommand
    data class Edit(val action: String, val revision: Int, val from: Int, val to: Int, val id: String, val name: String) : PlaybackCommand
    data object ClearQueue : PlaybackCommand
    data class Sleep(val minutes: Int, val count: Int, val fade: Int) : PlaybackCommand
    data class Seek(val milliseconds: Int) : PlaybackCommand
    data class ForgetSong(val uri: String) : PlaybackCommand
    data class ForgetTree(val uri: String) : PlaybackCommand
    data class Repeat(val mode: RepeatMode) : PlaybackCommand
    data class Shuffle(val enabled: Boolean) : PlaybackCommand
    data object ToggleShuffle : PlaybackCommand
    data object CycleRepeat : PlaybackCommand
    data object Pause : PlaybackCommand
    data object Resume : PlaybackCommand
    data object Stop : PlaybackCommand
    data object Previous : PlaybackCommand
    data object Next : PlaybackCommand
}
