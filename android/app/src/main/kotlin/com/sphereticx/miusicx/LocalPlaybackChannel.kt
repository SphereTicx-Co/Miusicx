package com.sphereticx.miusicx

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

internal class LocalPlaybackChannel(
    private val context: Context,
    messenger: BinaryMessenger,
) : ServiceConnection, EventChannel.StreamHandler {
    private val methods = MethodChannel(messenger, "com.sphereticx.miusicx/playback")
    private val events = EventChannel(messenger, "com.sphereticx.miusicx/playback_state")
    private val main = Handler(Looper.getMainLooper())
    private val waiting = mutableListOf<(PlaybackService?) -> Unit>()
    private var service: PlaybackService? = null
    private var sink: EventChannel.EventSink? = null
    @Volatile private var closed = false
    private var bindingFailed = false
    private val stateListener: (PlaybackSnapshot) -> Unit = { sink?.success(it.toMessage()) }
    private val bound: Boolean

    init {
        bound = context.bindService(Intent(context, PlaybackService::class.java), this, Context.BIND_AUTO_CREATE)
        methods.setMethodCallHandler { call, result ->
            val settings = context.getSharedPreferences("library_navigation", Context.MODE_PRIVATE)
            when (call.method) {
                "recentSleep" -> {
                    result.success(settings.getString("sleep", null))
                    return@setMethodCallHandler
                }
                "lastFolder", "dynamicMode" -> {
                    result.success(if (call.method == "lastFolder") settings.getString("folder", null)
                        else settings.getBoolean("dynamic", true))
                    return@setMethodCallHandler
                }
                "rememberFolder" -> {
                    settings.edit().putString("folder", call.arguments as String).apply()
                    result.success(null)
                    return@setMethodCallHandler
                }
            }
            if (call.method == "connect") {
                whenReady { if (it == null) result.error("player_unavailable", null, null) else result.success(null) }
                return@setMethodCallHandler
            }
            if (call.method == "artwork" || call.method == "originalArtwork") {
                val uri = call.argument<String>("uri")
                whenReady { target ->
                    if (target == null) result.success(null)
                    else target.replyArtwork(uri, call.method == "originalArtwork") {
                        if (!closed) result.success(it)
                    }
                }
                return@setMethodCallHandler
            }
            if (call.method == "queue") {
                whenReady { target ->
                    if (target == null) {
                        result.error("player_unavailable", null, null)
                    } else {
                        target.readQueue { if (!closed) result.success(it) }
                    }
                }
                return@setMethodCallHandler
            }
            if (call.method == "favorite" || call.method == "favorites") {
                val uri = call.argument<String>("uri")
                val enabled = call.argument<Boolean>("enabled") == true
                whenReady { target ->
                    if (target == null) {
                        result.error("player_unavailable", null, null)
                    } else {
                        if (call.method == "favorites") target.setFavorites(call.argument<List<String>>("ids").orEmpty().toSet(), enabled)
                        else target.setFavorite(uri, enabled)
                        result.success(null)
                    }
                }
                return@setMethodCallHandler
            }

            val command = when (call.method) {
                "closeTemporary" -> PlaybackCommand.CloseTemporary(call.arguments as String)
                "sleep" -> PlaybackCommand.Sleep(call.argument<Int>("minutes") ?: 0,
                    call.argument<Int>("count") ?: 0, call.argument<Int>("fade") ?: 0).also {
                    if (it.minutes > 0 || it.count > 0)
                        settings.edit().putString("sleep", "${it.minutes},${it.count},${it.fade}").apply()
                }
                "playQueue" -> PlaybackCommand.PlayQueue(
                    call.argument<List<Map<String, String?>>>("tracks").orEmpty(),
                    call.argument<Int>("index") ?: -1,
                    call.argument<Boolean>("shuffled"),
                )
                "playQueued" -> PlaybackCommand.PlayQueued(
                    call.argument<Int>("slot") ?: -1,
                    call.argument<Int>("queueRevision") ?: -1,
                )
                "append" -> PlaybackCommand.Append(call.argument<List<Map<String, String?>>>("tracks").orEmpty(), call.argument<Boolean>("next") == true)
                "setDynamic" -> PlaybackCommand.Dynamic(call.arguments as Boolean).also {
                    settings.edit().putBoolean("dynamic", it.enabled).apply()
                }
                "refreshTrack" -> PlaybackCommand.Refresh
                "editQueue" -> PlaybackCommand.Edit(
                    call.argument<String>("action").orEmpty(), call.argument<Int>("revision") ?: -1,
                    call.argument<Int>("from") ?: -1, call.argument<Int>("to") ?: -1,
                    call.argument<String>("id").orEmpty(), call.argument<String>("name").orEmpty().trim(),
                )
                "clearQueue" -> PlaybackCommand.ClearQueue
                "toggleShuffle" -> PlaybackCommand.ToggleShuffle
                "cycleRepeat" -> PlaybackCommand.CycleRepeat
                "pause" -> PlaybackCommand.Pause
                "resume" -> PlaybackCommand.Resume
                "stop" -> PlaybackCommand.Stop
                "previous" -> PlaybackCommand.Previous
                "next" -> PlaybackCommand.Next
                "seek" -> PlaybackCommand.Seek(call.argument<Int>("milliseconds") ?: 0)
                "repeat" -> PlaybackCommand.Repeat(
                    RepeatMode.entries.firstOrNull { it.name.equals(call.argument<String>("mode"), ignoreCase = true) }
                        ?: RepeatMode.OFF,
                )
                "shuffle" -> PlaybackCommand.Shuffle(call.argument<Boolean>("enabled") == true)
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            whenReady { target ->
                if (target == null) {
                    result.error("player_unavailable", null, null)
                } else {
                    try {
                        target.submit(command)
                        result.success(null)
                    } catch (_: RuntimeException) {
                        result.error("foreground_failed", null, null)
                    }
                }
            }
        }
        events.setStreamHandler(this)
    }

    override fun onServiceConnected(name: ComponentName, binder: IBinder) {
        if (closed) return
        val target = (binder as PlaybackService.LocalBinder).service
        service = target
        if (sink != null) target.listen(stateListener)
        finishWaiting(target)
    }

    override fun onServiceDisconnected(name: ComponentName) {
        service = null
    }

    override fun onNullBinding(name: ComponentName) = failBinding()

    override fun onBindingDied(name: ComponentName) = failBinding()

    override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink) {
        sink = eventSink
        service?.listen(stateListener)
    }

    override fun onCancel(arguments: Any?) {
        service?.unlisten(stateListener)
        sink = null
    }

    private fun whenReady(action: (PlaybackService?) -> Unit) {
        val target = service
        if (target != null || closed || !bound || bindingFailed) action(target)
        else waiting.add(action)
    }

    private fun finishWaiting(target: PlaybackService?) {
        val actions = waiting.toList()
        waiting.clear()
        actions.forEach { it(target) }
    }

    private fun failBinding() {
        service?.unlisten(stateListener)
        service = null
        bindingFailed = true
        finishWaiting(null)
        sink?.error("player_unavailable", null, null)
    }

    fun forgetSong(uri: String) {
        main.post { whenReady { it?.submit(PlaybackCommand.ForgetSong(uri)) } }
    }

    fun forgetTree(uri: String) {
        main.post { whenReady { it?.submit(PlaybackCommand.ForgetTree(uri)) } }
    }

    fun openAudio(uri: android.net.Uri) {
        whenReady { target ->
            if (target == null || runCatching { target.submit(PlaybackCommand.OpenAudio(uri)) }.isFailure) {
                android.widget.Toast.makeText(context, "No se pudo abrir el audio.", android.widget.Toast.LENGTH_SHORT).show()
            }
        }
    }

    fun close() {
        closed = true
        onCancel(null)
        service = null
        finishWaiting(null)
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        if (bound) context.unbindService(this)
    }
}
