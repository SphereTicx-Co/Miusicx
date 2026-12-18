package com.sphereticx.miusicx

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.MediaMetadata
import android.media.AudioManager
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Binder
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper

class PlaybackService : Service() {
    internal inner class LocalBinder : Binder() {
        val service get() = this@PlaybackService
    }

    private val binder = LocalBinder()
    private val main = Handler(Looper.getMainLooper())
    private val listeners = mutableSetOf<(PlaybackSnapshot) -> Unit>()
    private lateinit var engine: LocalPlaybackEngine
    private lateinit var session: MediaSession
    private lateinit var notifications: NotificationManager
    private lateinit var openApp: PendingIntent
    private lateinit var playAction: PendingIntent
    private lateinit var pauseAction: PendingIntent
    private lateinit var previousAction: PendingIntent
    private lateinit var nextAction: PendingIntent
    private lateinit var shuffleAction: PendingIntent
    private lateinit var repeatAction: PendingIntent
    private lateinit var artwork: PlaybackArtwork
    private val libraryActivity by lazy { LibraryActivityStore.of(applicationContext) }
    private var latest = PlaybackSnapshot()
    private var restoringQueue = false
    private var revision = 0L
    private var foreground = false
    private var destroyed = false
    private var notifiedSecond = -1
    private val pauseTimeout = Runnable {
        if (latest.temporary) submit(PlaybackCommand.Stop) else leaveForeground()
    }
    private val routeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY && foreground) {
                submit(PlaybackCommand.Pause)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        notifications = requireNotNull(getSystemService(NotificationManager::class.java))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Reproducción de Miusicx", NotificationManager.IMPORTANCE_LOW),
            )
        }
        openApp = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        playAction = notificationAction(ACTION_PLAY, 1)
        pauseAction = notificationAction(ACTION_PAUSE, 2)
        previousAction = notificationAction(ACTION_PREVIOUS, 3)
        nextAction = notificationAction(ACTION_NEXT, 4)
        shuffleAction = notificationAction(ACTION_SHUFFLE, 5)
        repeatAction = notificationAction(ACTION_REPEAT, 6)
        session = MediaSession(this, "Miusicx").apply {
            setSessionActivity(openApp)
            setExtras(Bundle().apply {
                putBoolean("android.media.playback.ALWAYS_RESERVE_SPACE_FOR.ACTION_SKIP_TO_PREVIOUS", true)
                putBoolean("android.media.playback.ALWAYS_RESERVE_SPACE_FOR.ACTION_SKIP_TO_NEXT", true)
            })
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = handleMediaCommand(PlaybackCommand.Resume)
                override fun onPause() = handleMediaCommand(PlaybackCommand.Pause)
                override fun onStop() = handleMediaCommand(PlaybackCommand.Stop)
                override fun onSkipToPrevious() = handleMediaCommand(PlaybackCommand.Previous)
                override fun onSkipToNext() = handleMediaCommand(PlaybackCommand.Next)
                override fun onSeekTo(pos: Long) =
                    handleMediaCommand(PlaybackCommand.Seek(pos.coerceIn(0, Int.MAX_VALUE.toLong()).toInt()))

                override fun onCustomAction(action: String, extras: Bundle?) {
                    when (action) {
                        ACTION_PAUSE -> handleMediaCommand(PlaybackCommand.Pause)
                        ACTION_SHUFFLE -> handleMediaCommand(PlaybackCommand.ToggleShuffle)
                        ACTION_REPEAT -> handleMediaCommand(PlaybackCommand.CycleRepeat)
                    }
                }
            }, main)
        }
        artwork = PlaybackArtwork(applicationContext, main) {
            if (!destroyed) {
                latest = latest.copy(
                    year = latest.year ?: artwork.year,
                    artworkAvailable = artwork.bitmap != null,
                    artworkPending = artwork.pending,
                    originalArtworkAvailable = artwork.originalAvailable,
                )
                listeners.toList().forEach { it(latest) }
                if (foreground) {
                    publishSession(latest)
                    updateNotification(latest)
                }
            }
        }
        engine = LocalPlaybackEngine(applicationContext, ::onEngineState)
        registerRouteReceiver()
    }

    @Suppress("DEPRECATION")
    private fun registerRouteReceiver() {
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(routeReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(routeReceiver, filter)
        }
    }

    override fun onBind(intent: Intent?): IBinder = binder

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // The bound client has already promoted the service before opening audio.
        if (!foreground) {
            stopSelf(startId)
            return START_NOT_STICKY
        }

        when (intent?.action) {
            ACTION_PLAY -> handleMediaCommand(PlaybackCommand.Resume)
            ACTION_PAUSE -> handleMediaCommand(PlaybackCommand.Pause)
            ACTION_PREVIOUS -> handleMediaCommand(PlaybackCommand.Previous)
            ACTION_NEXT -> handleMediaCommand(PlaybackCommand.Next)
            ACTION_SHUFFLE -> handleMediaCommand(PlaybackCommand.ToggleShuffle)
            ACTION_REPEAT -> handleMediaCommand(PlaybackCommand.CycleRepeat)
        }
        return START_NOT_STICKY
    }

    internal fun listen(listener: (PlaybackSnapshot) -> Unit) {
        listeners.add(listener)
        listener(latest)
    }

    internal fun unlisten(listener: (PlaybackSnapshot) -> Unit) {
        listeners.remove(listener)
    }

    internal fun replyArtwork(uri: String?, original: Boolean, send: (Any?) -> Unit) =
        artwork.reply(uri, original, send)

    internal fun readQueue(callback: (Map<String, Any>) -> Unit) = engine.readQueue(callback)

    internal fun setFavorites(ids: Set<String>, enabled: Boolean) {
        libraryActivity.setFavorites(ids, enabled)
        latest = latest.copy(favorite = latest.uri?.let(libraryActivity::isFavorite) ?: false,
            activityRevision = latest.activityRevision + 1)
        listeners.toList().forEach { it(latest) }
    }

    internal fun setFavorite(uri: String?, enabled: Boolean) {
        if (latest.temporary) return
        val active = latest.uri ?: return
        if (active.toString() != uri || latest.favorite == enabled) return
        libraryActivity.setFavorite(active, enabled)
        latest = latest.copy(favorite = enabled, activityRevision = latest.activityRevision + 1)
        listeners.toList().forEach { it(latest) }
    }

    internal fun submit(command: PlaybackCommand) {
        val startsAudio = when (command) {
            is PlaybackCommand.OpenAudio, is PlaybackCommand.PlayQueue, is PlaybackCommand.PlayQueued -> true
            PlaybackCommand.Resume -> latest.uri != null
            PlaybackCommand.Previous -> latest.canPrevious
            PlaybackCommand.Next -> latest.canNext
            else -> false
        }
        if (startsAudio) enterForeground()
        if (command is PlaybackCommand.OpenAudio) {
            restoringQueue = false
            latest = PlaybackSnapshot(temporary = true, uri = command.token, status = PlaybackStatus.LOADING,
                title = "Abriendo audio…",
                activityRevision = latest.activityRevision, statisticsRevision = latest.statisticsRevision)
            artwork.select(null)
            publishSession(latest)
            updateNotification(latest)
            listeners.toList().forEach { it(latest) }
        }
        if(command == PlaybackCommand.Refresh && !latest.temporary) artwork.select(null)
        engine.submit(command, ++revision)
    }

    private fun handleMediaCommand(command: PlaybackCommand) {
        if (foreground) submit(command)
    }

    private fun enterForeground() {
        main.removeCallbacks(pauseTimeout)
        if (foreground) return

        val intent = Intent(this, PlaybackService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
        try {
            val preparing = latest.copy(status = PlaybackStatus.LOADING)
            session.isActive = true
            publishSession(preparing)
            val notification = notification(preparing)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            foreground = true
        } catch (error: RuntimeException) {
            session.isActive = false
            stopSelf()
            throw error
        }
    }

    private fun onEngineState(state: PlaybackSnapshot, timingOnly: Boolean) {
        if (destroyed || state.revision != revision) return
        if (latest.temporary && !state.temporary) restoringQueue = true
        if (!timingOnly) {
            artwork.select(state.uri, state.temporary, state.embedded)
            artwork.preload(if (state.status == PlaybackStatus.PLAYING) state.nextArtworkUri else null)
        }
        val favorite = if (state.temporary) false else if (state.uri == latest.uri) latest.favorite else state.uri?.let(libraryActivity::isFavorite) ?: false
        latest = state.copy(
            year = state.year ?: artwork.year,
            favorite = favorite,
            activityRevision = latest.activityRevision + if (state.statisticsRevision != latest.statisticsRevision) 1 else 0,
            artworkAvailable = artwork.bitmap != null,
            artworkPending = artwork.pending,
            originalArtworkAvailable = artwork.originalAvailable,
        )
        listeners.toList().forEach { it(latest) }
        if (restoringQueue && state.status != PlaybackStatus.LOADING) {
            restoringQueue = false
            publishSession(latest)
            if (state.status != PlaybackStatus.PLAYING) leaveForeground()
        }
        if (!foreground || restoringQueue) return
        if (timingOnly) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU && notifiedSecond != state.position / 1000) {
                updateNotification(state)
            }
            return
        }

        main.removeCallbacks(pauseTimeout)
        when (state.status) {
            PlaybackStatus.IDLE, PlaybackStatus.STOPPED, PlaybackStatus.COMPLETED, PlaybackStatus.ERROR -> {
                publishSession(state)
                leaveForeground()
            }
            else -> {
                publishSession(state)
                updateNotification(state)
                if (state.status == PlaybackStatus.PAUSED && !state.awaitingFocus) {
                    main.postDelayed(pauseTimeout, PAUSE_GRACE_MS)
                }
            }
        }
    }

    private fun publishSession(state: PlaybackSnapshot) {
        val androidState = when (state.status) {
            PlaybackStatus.PLAYING -> PlaybackState.STATE_PLAYING
            PlaybackStatus.PAUSED -> PlaybackState.STATE_PAUSED
            PlaybackStatus.LOADING -> PlaybackState.STATE_BUFFERING
            else -> PlaybackState.STATE_STOPPED
        }
        var actions = PlaybackState.ACTION_STOP or when (state.status) {
            PlaybackStatus.PLAYING -> PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE
            PlaybackStatus.PAUSED -> if (state.awaitingFocus) {
                PlaybackState.ACTION_PAUSE
            } else {
                PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PLAY_PAUSE
            }
            else -> 0L
        }
        if (state.canPrevious) actions = actions or PlaybackState.ACTION_SKIP_TO_PREVIOUS
        if (state.canNext) actions = actions or PlaybackState.ACTION_SKIP_TO_NEXT
        if (state.duration > 0 && (state.status == PlaybackStatus.PLAYING || state.status == PlaybackStatus.PAUSED)) {
            actions = actions or PlaybackState.ACTION_SEEK_TO
        }

        val metadata = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, state.title ?: "Miusicx")
            .putString(MediaMetadata.METADATA_KEY_ARTIST, state.artist ?: "Artista desconocido")
            .putString(MediaMetadata.METADATA_KEY_ALBUM, state.album)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, state.duration.toLong())
        artwork.bitmap?.let { metadata.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, it) }
        session.setMetadata(metadata.build())

        val playback = PlaybackState.Builder()
            .setActions(actions)
            .setState(androidState, state.position.toLong(), if (state.status == PlaybackStatus.PLAYING) 1f else 0f)
        if (state.awaitingFocus) {
            playback.addCustomAction(ACTION_PAUSE, "Cancelar reanudación", android.R.drawable.ic_media_pause)
        }
        if (state.uri != null && !state.temporary) {
            playback.addCustomAction(ACTION_SHUFFLE, shuffleLabel(state), shuffleIcon(state))
            playback.addCustomAction(ACTION_REPEAT, repeatLabel(state), repeatIcon(state))
        }
        session.setPlaybackState(playback.build())
    }

    private fun updateNotification(state: PlaybackSnapshot) {
        notifiedSecond = state.position / 1000
        notifications.notify(NOTIFICATION_ID, notification(state))
    }

    @Suppress("DEPRECATION")
    private fun notification(state: PlaybackSnapshot): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        val style = Notification.MediaStyle().setMediaSession(session.sessionToken)
        var compactActions = 0
        if (state.canPrevious) {
            builder.addAction(android.R.drawable.ic_media_previous, "Anterior", previousAction)
            compactActions++
        }
        when {
            state.awaitingFocus -> {
                builder.addAction(android.R.drawable.ic_media_pause, "Cancelar reanudación", pauseAction)
                compactActions++
            }
            state.status == PlaybackStatus.PLAYING -> {
                builder.addAction(android.R.drawable.ic_media_pause, "Pausar", pauseAction)
                compactActions++
            }
            state.status == PlaybackStatus.PAUSED -> {
                builder.addAction(android.R.drawable.ic_media_play, "Reanudar", playAction)
                compactActions++
            }
        }
        if (state.canNext) {
            builder.addAction(android.R.drawable.ic_media_next, "Siguiente", nextAction)
            compactActions++
        }
        if (compactActions > 0) style.setShowActionsInCompactView(*IntArray(compactActions) { it })
        if (state.uri != null && !state.temporary) {
            builder.addAction(shuffleIcon(state), shuffleLabel(state), shuffleAction)
            builder.addAction(repeatIcon(state), repeatLabel(state), repeatAction)
        }
        artwork.bitmap?.let { builder.setLargeIcon(it) }
        if (state.duration > 0) builder.setProgress(state.duration, state.position, false)
        return builder
            .setSmallIcon(R.drawable.ic_playback_notification)
            .setContentTitle(state.title ?: "Miusicx")
            .setContentText(state.artist ?: if (state.uri != null) "Artista desconocido" else null)
            .setContentIntent(openApp)
            .setOnlyAlertOnce(true)
            .setOngoing(state.status != PlaybackStatus.PAUSED)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setStyle(style)
            .build()
    }

    private fun shuffleIcon(state: PlaybackSnapshot) =
        if (state.shuffled) R.drawable.ic_session_shuffle_on else R.drawable.ic_session_shuffle

    private fun shuffleLabel(state: PlaybackSnapshot) =
        if (state.shuffled) "Aleatorio activado. Desactivar" else "Aleatorio desactivado. Activar"

    private fun repeatIcon(state: PlaybackSnapshot) = when (state.repeat) {
        RepeatMode.OFF -> R.drawable.ic_session_repeat
        RepeatMode.ALL -> R.drawable.ic_session_repeat_all
        RepeatMode.ONE -> R.drawable.ic_session_repeat_one
    }

    private fun repeatLabel(state: PlaybackSnapshot) = when (state.repeat) {
        RepeatMode.OFF -> "Sin repetición. Repetir todo"
        RepeatMode.ALL -> "Repitiendo todo. Repetir canción"
        RepeatMode.ONE -> "Repitiendo canción. Desactivar repetición"
    }

    private fun notificationAction(action: String, requestCode: Int) = PendingIntent.getService(
        this, requestCode, Intent(this, PlaybackService::class.java).setAction(action),
        PendingIntent.FLAG_IMMUTABLE,
    )

    private fun leaveForeground() {
        main.removeCallbacks(pauseTimeout)
        if (!foreground) return
        foreground = false
        session.isActive = false
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        destroyed = true
        unregisterReceiver(routeReceiver)
        listeners.clear()
        leaveForeground()
        artwork.close()
        session.release()
        engine.close()
        super.onDestroy()
    }

    private companion object {
        const val CHANNEL_ID = "miusicx_playback"
        const val NOTIFICATION_ID = 104
        const val PAUSE_GRACE_MS = 60_000L
        const val ACTION_PLAY = "com.sphereticx.miusicx.PLAYBACK_PLAY"
        const val ACTION_PAUSE = "com.sphereticx.miusicx.PLAYBACK_PAUSE"
        const val ACTION_PREVIOUS = "com.sphereticx.miusicx.PLAYBACK_PREVIOUS"
        const val ACTION_NEXT = "com.sphereticx.miusicx.PLAYBACK_NEXT"
        const val ACTION_SHUFFLE = "com.sphereticx.miusicx.PLAYBACK_SHUFFLE"
        const val ACTION_REPEAT = "com.sphereticx.miusicx.PLAYBACK_REPEAT"
    }
}
