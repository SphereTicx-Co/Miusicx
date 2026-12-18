package com.sphereticx.miusicx

import android.content.Context
import android.content.res.AssetFileDescriptor
import android.net.Uri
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
    private val directory by lazy { QueueDirectory(context) }
    private lateinit var store: PlaybackStore
    // Reading a queue at cold start must not create a new persistence generation.
    private var libraryCommandReceived = false
    private val sleep = SleepTimer()
    private val stopAfter get() = sleep.songs == 1
    private fun now() = android.os.SystemClock.elapsedRealtime()

    private fun volume(gain: Float) {
        player?.setVolume(gain, gain)
    }

    private fun configureSleep(minutes: Int = 0, songs: Int = 0, fade: Int = 0) {
        worker.removeCallbacks(sleepTick)
        sleep.set(now(), minutes, songs, fade)
        volume(sleep.gain(now(), position, duration))
        if (sleep.timed || sleep.songs > 0) worker.post(sleepTick)
        queueRevision++
    }

    private val sleepTick: Runnable = object : Runnable {
        override fun run() {
            updatePlayer {
                val time = now()
                if (sleep.timed && sleep.remaining(time) == 0L) {
                    pausePlayer()
                    configureSleep()
                    pause()
                } else {
                    val playing = status == PlaybackStatus.PLAYING
                    val at = if (playing && !seeking) player?.currentPosition ?: position else position
                    val gain = sleep.gain(time, at, duration)
                    if (playing && sleep.fade > 0) volume(gain)
                    if (!playing && sleep.timed) emit(timingOnly = true)
                    worker.postDelayed(this, if (playing && gain < 1f) 80L else if (playing) 300L else 1000L)
                }
            }
        }
    }
    private var unregisterCallListener: (() -> Unit)? = null

    private var player: MediaPlayer? = null
    // The ordinary queue, order and store stay in place throughout a preview.
    private var temporary: PlaybackSnapshot? = null
    private var checkpoint: PlaybackSnapshot? = null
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
    private var pendingMs = 0L
    private var lastStatsUpdate = 0L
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
        store = PlaybackStore(context, directory.active)
        val grants = context.contentResolver.persistedUriPermissions
            .filter { it.isReadPermission }.map { it.uri }.toSet()
        val saved = store.read(grants) ?: return
        queue = saved.tracks
        order.restore(saved.shuffled, saved.repeat, saved.order, saved.history, saved.branch, saved.discarded, saved.manual,
            context.getSharedPreferences("library_navigation", android.content.Context.MODE_PRIVATE)
            .getBoolean("dynamic", true))
        if (saved.index in queue.indices) {
            load(saved.index, startWhenReady = false, initialPosition = saved.position, restoring = true)
        } else {
            emit()
        }
    }

    fun submit(command: PlaybackCommand, version: Long) {
        worker.post {
            revision = version
            updatePlayer {
                if (temporary == null && command !is PlaybackCommand.OpenAudio &&
                    command !is PlaybackCommand.CloseTemporary) libraryCommandReceived = true
                if (temporary != null && command !is PlaybackCommand.OpenAudio &&
                    command !is PlaybackCommand.CloseTemporary && command !is PlaybackCommand.Seek &&
                    command != PlaybackCommand.Pause && command != PlaybackCommand.Resume &&
                    command != PlaybackCommand.Stop) {
                    emit()
                    return@updatePlayer
                }
                when (command) {
                    is PlaybackCommand.OpenAudio -> openAudio(command.uri, command.token)
                    is PlaybackCommand.CloseTemporary -> {
                        if (temporary?.uri?.toString() == command.token) finishTemporary() else emit()
                    }
                    is PlaybackCommand.Sleep -> {
                        configureSleep(command.minutes, command.count, command.fade)
                        emit()
                    }
                    is PlaybackCommand.PlayQueue -> playQueue(command)
                    is PlaybackCommand.Edit -> edit(command)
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
                    PlaybackCommand.Stop -> if (temporary != null) finishTemporary() else stop()
                    PlaybackCommand.Previous -> order.previous(index)?.let { load(it) } ?: emit()
                    PlaybackCommand.Next -> order.next(index, false, ::sameSong)?.let { load(it) } ?: emit()
                    is PlaybackCommand.Seek -> seek(command.milliseconds)
                    is PlaybackCommand.ForgetTree -> forgetTracks { it.tree.toString() == command.uri }
                    is PlaybackCommand.ForgetSong -> forgetTracks { it.uri.toString() == command.uri }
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

    private fun edit(command: PlaybackCommand.Edit) {
        if (queueRevision != command.revision) return emit()
        val from = command.from
        val to = command.to
        when (command.action) {
            "move" -> if (from in order.indices.indices && to in order.indices.indices) order.move(from, to, index)
            "remove" -> {
                val removed = order.indices.getOrNull(from)
                if (removed != null && removed != index) {
                    val keep = queue.indices.filter { it != removed }
                    val mapping = keep.withIndex().associate { (new, old) -> old to new }
                    queue = keep.map { queue[it] }
                    order.remap(mapping)
                    index = mapping[index] ?: -1
                }
            }
            "stopAfter" -> configureSleep(songs = if (stopAfter) 0 else 1)
            "create" -> {
                val id = java.util.UUID.randomUUID().toString()
                PlaybackStore(context, id).save(queue, order, index, position, synchronous = true)
                directory.update("create", id, command.name)
            }
            "select" -> if (command.id in directory.names && command.id != directory.active) {
                pausePlayer()
                releaseFocus()
                store.save(queue, order, index, position, synchronous = true)
                releasePlayer()
                directory.update("select", command.id, "")
                queue = emptyList()
                index = -1
                status = PlaybackStatus.IDLE
                error = null
                position = 0
                duration = 0
                order.reset(0, -1, false)
                if (sleep.songs > 0) configureSleep()
                queueRevision++
                restore()
                if (index < 0) emit()
                return
            }
            "delete", "rename" -> directory.update(command.action, command.id, command.name)
        }
        if (command.action != "move" && command.action != "remove") queueRevision++
        emit()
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

    private fun openAudio(uri: Uri, token: Uri) {
        if (temporary == null) {
            val prior = status
            pausePlayer()
            worker.removeCallbacks(sleepTick)
            checkpoint = lastSnapshot.copy(position = position, status = prior, duration = duration)
            if (prior == PlaybackStatus.PLAYING) store.save(queue, order, index, position, synchronous = true)
        }
        releasePlayer()
        releaseFocus()
        temporary = PlaybackSnapshot(temporary = true, uri = token)
        position = 0
        duration = 0
        error = null
        status = PlaybackStatus.LOADING
        autoplay = !callActive
        TemporaryAudio.open(context, uri).use { source ->
            temporary = TemporaryAudio.describe(context, uri, source, token)
            duration = requireNotNull(temporary).duration
            emit()
            prepare(source, duration)
        }
    }

    private fun finishTemporary(failed: Boolean = false) {
        val saved = checkpoint ?: return
        releasePlayer()
        releaseFocus()
        temporary = null
        checkpoint = null
        if (failed) main.post {
            android.widget.Toast.makeText(context, "No se pudo abrir el audio.", android.widget.Toast.LENGTH_SHORT).show()
        }
        if (sleep.timed || sleep.songs > 0) worker.post(sleepTick)
        if (saved.status in setOf(PlaybackStatus.PLAYING, PlaybackStatus.PAUSED, PlaybackStatus.LOADING)
            && index in queue.indices) {
            load(index, startWhenReady = false, initialPosition = saved.position, restoring = true)
        } else {
            status = saved.status
            position = saved.position
            duration = saved.duration
            error = saved.error
            emit()
        }
    }

    private fun load(selected: Int, startWhenReady: Boolean = true, initialPosition: Int = 0, restoring: Boolean = false) {
        releasePlayer()

        if (!restoring) store.session = java.util.UUID.randomUUID().toString()
        val track = queue[selected]
        index = selected
        position = initialPosition
        duration = track.duration
        error = null
        status = PlaybackStatus.LOADING
        autoplay = startWhenReady && !resumeOnFocusGain && !callActive
        emit()

        val hasGrant = context.contentResolver.persistedUriPermissions.any {
            it.isReadPermission && it.uri == track.tree
        }
        if (!hasGrant) throw SecurityException()
        checkNotNull(context.contentResolver.openAssetFileDescriptor(track.uri, "r")).use {
            prepare(it, track.duration)
        }
    }

    private fun prepare(source: AssetFileDescriptor, fallbackDuration: Int) {
        val active = MediaPlayer()
        player = active
        active.setWakeMode(context, PowerManager.PARTIAL_WAKE_LOCK)
        active.setAudioAttributes(attributes)
        active.setOnPreparedListener { prepared ->
            if (player !== prepared) return@setOnPreparedListener
            updatePlayer {
                duration = prepared.duration.takeIf { it > 0 } ?: fallbackDuration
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
            if (player !== completed || status == PlaybackStatus.COMPLETED) return@setOnCompletionListener
            updatePlayer {
                if (temporary != null) {
                    finishTemporary()
                    return@updatePlayer
                }
                if (status == PlaybackStatus.PLAYING && !seeking) confirmPlayback(completed.currentPosition, true)
                val stopHere = sleep.complete()
                if (stopHere) configureSleep()
                val next = if (!stopHere && (status == PlaybackStatus.PLAYING || resumeOnFocusGain)) {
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
                    if (sleep.songs > 0) configureSleep()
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
                startedAt = position
                emit()
            }
        }
        active.setOnErrorListener { failed, _, _ ->
            if (player === failed) updatePlayer { fail("playback_failed") }
            true
        }

        active.setDataSource(source)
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
        startedAt = active.currentPosition
        startedTrack = if (temporary == null) queue.getOrNull(index)?.uri else null
        volume(if (temporary == null) sleep.gain(now(), startedAt ?: position, duration) else 1f)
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
            confirmPlayback(position, true)
        }
        worker.removeCallbacks(ticker)
        status = PlaybackStatus.PAUSED
    }

    private fun confirmPlayback(position: Int, flush: Boolean = false) {
        val uri = startedTrack ?: return
        val start = startedAt ?: return
        startedAt = position
        pendingMs += (position - start).coerceAtLeast(0)
        if (pendingMs == 0L || (counted && !flush && pendingMs < 5000)) return
        if (runCatching { LibraryActivityStore.of(context).record(uri, store.session, pendingMs) }.isSuccess) {
            pendingMs = 0
            // The UI snapshot includes every track. Persist often, refresh the full
            // library on transitions and at most once per minute while playing.
            val now = android.os.SystemClock.elapsedRealtime()
            if (!counted || flush || now - lastStatsUpdate >= 60_000) {
                statisticsRevision++
                lastStatsUpdate = now
            }
            counted = true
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
                if (temporary == null && index in queue.indices && duration > 0 && position >= duration) load(index)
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
        configureSleep()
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
        if (!seeking && status == PlaybackStatus.PLAYING) confirmPlayback(active.currentPosition, true)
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
        if (temporary != null) {
            try { finishTemporary(failed = true) } catch (_: Exception) { fail("playback_failed") }
            return
        }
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
            runCatching { confirmPlayback(active.currentPosition, true) }
        }
        pendingMs = 0L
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
            val snapshot = mapOf("revision" to queueRevision, "entries" to entries,
                "names" to directory.names.toMap(), "current" to directory.active, "stopAfter" to stopAfter)
            main.post { callback(snapshot) }
        }
    }

    private fun emit(timingOnly: Boolean = false) {
        temporary?.let {
            val snapshot = it.copy(revision = revision, status = status, position = position,
                duration = duration, error = error, awaitingFocus = resumeOnFocusGain,
                queueRevision = queueRevision, statisticsRevision = statisticsRevision)
            main.post { onState(snapshot, timingOnly) }
            return
        }
        if (libraryCommandReceived) runCatching { store.save(queue, order, index, position, timingOnly) }
        if (timingOnly) {
            val tick = lastSnapshot.copy(sleepMs = sleep.remaining(now()), position = position, revision = revision, statisticsRevision = statisticsRevision)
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
            sleepMs = sleep.remaining(now()), sleepSongs = sleep.songs, sleepFade = sleep.fade,
            awaitingFocus = resumeOnFocusGain,
            error = error,
        )
        lastSnapshot = snapshot
        main.post { onState(snapshot, false) }
    }

    private fun forgetTracks(matches: (PlaybackTrack) -> Boolean) {
        val activeTrack = queue.getOrNull(index)
        if (activeTrack != null) {
            val remaining = queue.indices.filter { !matches(queue[it]) }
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
                if (temporary == null && libraryCommandReceived) store.save(queue, order, index, position, synchronous = true)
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
