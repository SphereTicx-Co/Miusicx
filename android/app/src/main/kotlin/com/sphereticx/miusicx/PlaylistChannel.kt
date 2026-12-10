package com.sphereticx.miusicx

import android.app.Activity
import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

internal class PlaylistChannel(activity: Activity, messenger: BinaryMessenger) {
    private val preferences = activity.getSharedPreferences("miusicx_playlists", Context.MODE_PRIVATE)
    private val executor = Executors.newSingleThreadExecutor()
    private val channel = MethodChannel(messenger, "com.sphereticx.miusicx/playlists")
    private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            val operation: () -> Any? = when (call.method) {
                "read" -> ({ preferences.getString("lists", "[]") })
                "write" -> {
                    val data = call.argument<String>("data")
                    val save: () -> Any? = {
                        check(data != null)
                        check(preferences.edit().putString("lists", data).commit())
                        null
                    }
                    save
                }
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            executor.execute {
                try {
                    val value = operation()
                    activity.runOnUiThread { if (!closed) result.success(value) }
                } catch (_: Exception) {
                    activity.runOnUiThread { if (!closed) result.error("playlist_storage", null, null) }
                }
            }
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        executor.shutdown()
    }
}
