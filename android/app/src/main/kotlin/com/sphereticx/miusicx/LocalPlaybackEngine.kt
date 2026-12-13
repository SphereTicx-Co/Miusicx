package com.sphereticx.miusicx

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import java.util.concurrent.Executor

internal class LocalPlaybackEngine(
    private val context: Context,
    private val onState: (PlaybackSnapshot, Boolean) -> Unit,
) {
    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("MiusicxPlayback").apply { start() }
    private val worker = Handler(thread.looper)
    private val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()
    private val focus = PlaybackAudioFocus(context, attributes, worker, ::onFocusChanged)
    private val audioManager = requireNotNull(context.getSystemService(AudioManager::class.java))
    private val order = PlaybackOrder()
    private val store = PlaybackStore(context)
    private var unregisterCallListener: (() -> Unit)? = null

    private var player: MediaPlayer? = null
    private var queue = emptyList<PlaybackTrack>()
    private var publishedQueue = queue
    private var publishedOrder = order.indices
    private var queueRevision = 0
    private var lastSnapshot = PlaybackSnapshot()
    private var index = -1
    private var status = PlaybackStatus.IDLE
    private var position = 0
    private var duration = 0
    private var seeking = false
    private var autoplay = false
    private var resumeOnFocusGain = false
    private var callActive = false
    private var error: String? = null
    private var revision = 0L
    private var statisticsRevision = 0L
    private var counted = false
    private var startedAt: Int? = null
    private var startedTrack: android.net.Uri? = null

    private val ticker = object : Runnable {
        override fun run() {
            val active = player ?: return
            if (status != PlaybackStatus.PLAYING) return
            updatePlayer {
                if (!seeking) {
                    position = active.currentPosition
                    confirmPlayback(position)
                }
                emit(timingOnly = true)
                worker.postDelayed(this, 400L)
            }
        }
    }

    init {
        worker.post {
            callActive = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && isCallMode(audioManager.mode)
            updatePlayer { restore() }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val listener = AudioManager.OnModeChangedListener { mode ->
                updatePlayer { updateCallMode(mode) }
            }
            audioManager.addOnModeChangedListener(Executor { worker.post(it) }, listener)
            unregisterCallListener = { audioManager.removeOnModeChangedListener(listener) }
        }
    }

    private fun restore() {
        val grants = context.contentResolver.persistedUriPermissions
            .filter { it.isReadPermission }.map { it.uri }.toSet()
        val saved = store.read(grants) ?: return
        queue = saved.tracks
        order.restore(saved.shuffled, saved.repeat, saved.order, saved.history, saved.branch, saved.discarded, saved.manual,
            context.getSharedPreferences("library_navigation", android.content.Context.MODE_PRIVATE)
            .getBoolean("dynamic", true))
        if (saved.index in queue.indices) {
            load(saved.index, startWhenReady = false, initialPosition = saved.position)
        } else {
            emit()
        }
    }

    fun submit(command: PlaybackCommand, version: Long) {
        worker.post {
            revision = version
            updatePlayer {
                when (command) {
                    is PlaybackCommand.PlayQueue -> playQueue(command)
                    is PlaybackCommand.PlayQueued -> playQueued(command)
                    is PlaybackCommand.Append -> {
                        val additions = command.tracks.map { PlaybackTrack.from(it) }
                        val start = queue.size
                        queue = queue + additions
                        if (start == 0 && queue.isNotEmpty()) {
                            order.reset(queue.size, 0)
                            load(0, startWhenReady = false)
                        } else {
                            order.append((start until queue.size).toList(), index, command.next)
                            emit()
                        }
                    }
                    is PlaybackCommand.Dynamic -> {
                        order.setDynamic(command.enabled, index)
                        emit()
                    }
                    PlaybackCommand.Refresh -> {
                        queue = queue.map { SongFiles.updated(context,it) }
                        emit()
                    }
                    PlaybackCommand.ClearQueue -> clearQueue()
                    PlaybackCommand.Pause -> pause()
                    PlaybackCommand.Resume -> resume()
                    PlaybackCommand.Stop -> stop()
                    PlaybackCommand.Previous -> order.previous(index)?.let { load(it) } ?: emit()
                    PlaybackCommand.Next -> order.next(index, false, ::sameSong)?.let { load(it) } ?: emit()
                    is PlaybackCommand.Seek -> seek(command.milliseconds)
                    is PlaybackCommand.ForgetTree -> forgetTree(command.uri)
                    PlaybackCommand.CycleRepeat -> {
                        order.repeat = when (order.repeat) {
                            RepeatMode.OFF -> RepeatMode.ALL
                            RepeatMode.ALL -> RepeatMode.ONE
                            RepeatMode.ONE -> RepeatMode.OFF
                        }
                        emit()
                    }
                    PlaybackCommand.ToggleShuffle -> {
                        order.changeShuffle(!order.shuffled, queue.size, index)
                        emit()
                    }
                    is PlaybackCommand.Repeat -> {
                        order.repeat = command.mode
                        emit()
                    }
                    is PlaybackCommand.Shuffle -> {
                        order.changeShuffle(command.enabled, queue.size, index)
                        emit()
                    }
                }
            }
        }
    }

    private fun sameSong(first: Int, second: Int) = queue[first].uri == queue[second].uri

    private fun playQueue(command: PlaybackCommand.PlayQueue) {
        val tracks = command.tracks.map { PlaybackTrack.from(it) }
        require(command.index in tracks.indices)
        queue = tracks
        order.reset(queue.size, command.index, command.shuffled ?: order.shuffled)
        load(command.index)
    }

    private fun playQueued(command: PlaybackCommand.PlayQueued) {
        val selected = order.indices.getOrNull(command.slot)
        if (command.queueRevision != queueRevision || selected == null) {
            emit()
        } else if (selected != index) {
            order.select(index, selected)
            load(selected)
        } else if (status == PlaybackStatus.PLAYING) {
            emit()
        } else {
            resume()
        }
    }

    private fun clearQueue() {
        val current = queue.getOrNull(index)
        if (current != null && queue.size > 1) {
            queue = listOf(current)
            index = 0
            order.reset(queue.size, index)
        }
        emit()
    }

    private fun load(selected: Int, startWhenReady: Boolean = true, initialPosition: Int = 0) {
        releasePlayer()
        val track = queue[selected]
        index = selected
        position = initialPosition
        duration = track.duration
        error = null
        status = PlaybackStatus.LOADING
        autoplay = startWhenReady && !resumeOnFocusGain && !callActive
        emit()

        val active = MediaPlayer()
        player = active
        active.setWakeMode(context, PowerManager.PARTIAL_WAKE_LOCK)
        active.setAudioAttributes(attributes)
        active.setOnPreparedListener { prepared ->
            if (player !== prepared) return@setOnPreparedListener
            updatePlayer {
                duration = prepared.duration.takeIf { it > 0 } ?: track.duration
                status = PlaybackStatus.PAUSED
                if (position > 0 && duration > 0) {
                    position = position.coerceAtMost(duration)
                    seekTo(prepared, position)
                    seeking = true
                }
                if (autoplay) start(prepared) else emit()
            }
        }
        active.setOnCompletionListener { completed ->
            if (player !== completed) return@setOnCompletionListener
            updatePlayer {
                if (status == PlaybackStatus.PLAYING && !seeking) confirmPlayback(completed.currentPosition)
                val next = if (status == PlaybackStatus.PLAYING || resumeOnFocusGain) {
                    order.next(index, true, ::sameSong)
                } else {
                    null
                }
                if (next != null) {
                    load(next)
                } else {
                    releaseFocus()
                    worker.removeCallbacks(ticker)
                    seeking = false
                    position = duration
                    status = PlaybackStatus.COMPLETED
                    emit()
                }
            }
        }
        active.setOnSeekCompleteListener { moved ->
            if (player !== moved) return@setOnSeekCompleteListener
            updatePlayer {
                seeking = false
                position = moved.currentPosition
                if (!counted && startedAt != null) startedAt = position
                emit()
            }
        }
        active.setOnErrorListener { failed, _, _ ->
            if (player === failed) fail("playback_failed")
            true
        }

        val hasGrant = context.contentResolver.persistedUriPermissions.any {
            it.isReadPermission && it.uri == track.tree
        }
        if (!hasGrant) throw SecurityException()
        val source = checkNotNull(context.contentResolver.openAssetFileDescriptor(track.uri, "r"))
        source.use { active.setDataSource(it) }
        active.prepareAsync()
    }

    private fun start(active: MediaPlayer) {
        if (callActive || isCallMode(audioManager.mode)) {
            autoplay = false
            status = PlaybackStatus.PAUSED
            error = "call_active"
            emit()
            return
        }
        if (!focus.acquire()) {
            status = PlaybackStatus.PAUSED
            error = "focus_denied"
            emit()
            return
        }
        error = null
        if (!counted) {
            startedAt = active.currentPosition
            startedTrack = queue.getOrNull(index)?.uri
        }
        active.start()
        status = PlaybackStatus.PLAYING
        emit()
        worker.removeCallbacks(ticker)
        worker.post(ticker)
    }

    private fun pause() {
        pausePlayer()
        releaseFocus()
        error = null
        emit()
    }

    private fun pausePlayer() {
        autoplay = false
        val active = player
        if (status != PlaybackStatus.PLAYING || active == null) return
        active.pause()
        if (!seeking) {
            position = active.currentPosition
            confirmPlayback(position)
        }
        worker.removeCallbacks(ticker)
        status = PlaybackStatus.PAUSED
    }

    private fun confirmPlayback(position: Int) {
        val start = startedAt ?: return
        if (counted || position <= start) return
        val uri = startedTrack ?: return
        if (runCatching { LibraryActivityStore.of(context).record(uri) }.isSuccess) {
            counted = true
            statisticsRevision++
        }
    }

    private fun releaseFocus() {
        resumeOnFocusGain = false
        focus.abandon()
    }

    private fun isCallMode(mode: Int) =
        mode == AudioManager.MODE_RINGTONE || mode == AudioManager.MODE_IN_CALL ||
            mode == AudioManager.MODE_IN_COMMUNICATION

    private fun updateCallMode(mode: Int) {
        val active = isCallMode(mode)
        if (callActive == active) return
        callActive = active
        if (active) {
            interruptTemporarily()
        } else {
            resumeIfReady()
        }
    }

    private fun interruptTemporarily() {
        resumeOnFocusGain = resumeOnFocusGain || status == PlaybackStatus.PLAYING ||
            (status == PlaybackStatus.LOADING && autoplay && focus.hasRequest)
        pausePlayer()
        emit()
    }

    private fun resumeIfReady() {
        if (!resumeOnFocusGain || callActive || !focus.hasFocus) return
        resumeOnFocusGain = false
        resume()
    }

    private fun onFocusChanged(change: Int) = updatePlayer {
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT, AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                interruptTemporarily()
            }
            AudioManager.AUDIOFOCUS_LOSS -> {
                pausePlayer()
                releaseFocus()
                emit()
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                resumeIfReady()
            }
            else -> Unit
        }
    }

    private fun resume() {
        if (resumeOnFocusGain) {
            emit()
            return
        }
        when (status) {
            PlaybackStatus.PAUSED -> {
                if (index in queue.indices && duration > 0 && position >= duration) load(index)
                else player?.let { start(it) } ?: emit()
            }
            PlaybackStatus.STOPPED, PlaybackStatus.COMPLETED, PlaybackStatus.ERROR ->
                if (index in queue.indices) load(index) else emit()
            PlaybackStatus.LOADING -> {
                autoplay = !callActive
                emit()
            }
            else -> emit()
        }
    }

    private fun stop() {
        if (index !in queue.indices) {
            emit()
            return
        }
        releasePlayer()
        releaseFocus()
        position = 0
        error = null
        status = PlaybackStatus.STOPPED
        emit()
    }

    private fun seek(milliseconds: Int) {
        val active = player
        if (status !in seekableStatuses || duration <= 0 || active == null) {
            emit()
            return
        }
        position = milliseconds.coerceIn(0, duration)
        seekTo(active, position)
        seeking = true
        if (status == PlaybackStatus.COMPLETED) status = PlaybackStatus.PAUSED
        emit()
    }

    @Suppress("DEPRECATION")
    private fun seekTo(active: MediaPlayer, milliseconds: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            active.seekTo(milliseconds.toLong(), MediaPlayer.SEEK_CLOSEST)
        } else {
            active.seekTo(milliseconds)
        }
    }

    private fun updatePlayer(action: () -> Unit) {
        try {
            action()
        } catch (_: SecurityException) {
            fail("access_lost")
        } catch (_: Exception) {
            fail("playback_failed")
        }
    }

    private fun fail(code: String) {
        releasePlayer()
        releaseFocus()
        position = 0
        duration = 0
        status = PlaybackStatus.ERROR
        error = code
        emit()
    }

    private fun releasePlayer() {
        worker.removeCallbacks(ticker)
        autoplay = false
        val active = player
        if (active != null && status == PlaybackStatus.PLAYING && !seeking) {
            runCatching { confirmPlayback(active.currentPosition) }
        }
        counted = false
        startedAt = null
        startedTrack = null
        seeking = false
        player = null
        active?.release()
    }

    fun readQueue(callback: (Map<String, Any>) -> Unit) {
        worker.post {
            val entries = order.indices.mapNotNull { index ->
                queue.getOrNull(index)?.let {
                    mapOf("title" to it.title, "artist" to it.artist, "uri" to it.uri.toString())
                }
            }
            val snapshot = mapOf("revision" to queueRevision, "entries" to entries)
            main.post { callback(snapshot) }
        }
    }

    private fun emit(timingOnly: Boolean = false) {
        runCatching { store.save(queue, order, index, position, timingOnly) }
        if (timingOnly) {
            val tick = lastSnapshot.copy(position = position, revision = revision, statisticsRevision = statisticsRevision)
            main.post { onState(tick, true) }
            return
        }
        if (publishedQueue !== queue || publishedOrder !== order.indices) {
            publishedQueue = queue
            publishedOrder = order.indices
            queueRevision++
        }
        val track = queue.getOrNull(index)
        val slot = order.indices.indexOf(index)
        val snapshot = PlaybackSnapshot(
            revision = revision,
            status = status,
            uri = track?.uri,
            title = track?.title,
            artist = track?.artist,
            album = track?.album,
            year = track?.year,
            queueRevision = queueRevision,
            statisticsRevision = statisticsRevision,
            index = slot,
            nextArtworkUri = if (slot >= 0 && !order.live) order.indices.getOrNull(slot + 1)?.let { queue[it].uri } else null,
            count = queue.size,
            canPrevious = order.canPrevious(index),
            canNext = order.canNext(index),
            repeat = order.repeat,
            shuffled = order.shuffled,
            position = position,
            duration = duration,
            awaitingFocus = resumeOnFocusGain,
            error = error,
        )
        lastSnapshot = snapshot
        main.post { onState(snapshot, false) }
    }

    private fun forgetTree(uri: String) {
        val activeTrack = queue.getOrNull(index)
        if (activeTrack != null) {
            val remaining = queue.indices.filter { queue[it].tree.toString() != uri }
            val remap = remaining.withIndex().associate { (newIndex, oldIndex) -> oldIndex to newIndex }
            queue = remaining.map { queue[it] }
            order.remap(remap)
            index = remap[index] ?: -1
            if (index < 0) {
                // A removed source may still have a readable descriptor until released.
                releasePlayer()
                releaseFocus()
                val first = order.indices.firstOrNull()
                if (first != null) {
                    load(first, startWhenReady = false)
                    return
                }
                position = 0
                duration = 0
                status = PlaybackStatus.IDLE
                error = null
            }
        }
        emit()
    }

    fun close() {
        unregisterCallListener?.invoke()
        // Drain accepted commands and restoration before saving the final checkpoint.
        worker.removeCallbacks(ticker)
        worker.post {
            if (status == PlaybackStatus.PLAYING && !seeking) {
                runCatching { player?.currentPosition }.getOrNull()?.let { position = it }
            }
            try {
                store.save(queue, order, index, position, synchronous = true)
            } finally {
                releasePlayer()
                releaseFocus()
                worker.removeCallbacksAndMessages(null)
            }
        }
        thread.quitSafely()
    }

    private companion object {
        val seekableStatuses = setOf(PlaybackStatus.PLAYING, PlaybackStatus.PAUSED, PlaybackStatus.COMPLETED)
    }
}
