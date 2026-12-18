package com.sphereticx.miusicx

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import java.io.ByteArrayOutputStream
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

internal class PlaylistChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val preferences = activity.getSharedPreferences("miusicx_playlists", Context.MODE_PRIVATE)
    private val executor = Executors.newSingleThreadExecutor()
    private val channel = MethodChannel(messenger, "com.sphereticx.miusicx/playlists")
    private var closed = false

    private var pending: MethodChannel.Result? = null
    private var lyric = false
    private var export: String? = null
    private val request = 6831

    private fun pick(result: MethodChannel.Result, text: String?, name: String?) {
        if (pending != null) return result.error("busy", null, null)
        pending = result
        export = text
        val intent = Intent(if (text == null) Intent.ACTION_OPEN_DOCUMENT else Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
        intent.type = when {
            text == null -> "*/*"
            name?.endsWith(".txt") == true -> "text/plain"
            name?.endsWith(".lrc") == true -> "application/octet-stream"
            else -> "audio/x-mpegurl"
        }
        if (text != null) intent.putExtra(Intent.EXTRA_TITLE, name)
        try {
            activity.startActivityForResult(intent, request)
        } catch (_: Exception) {
            pending = null
            export = null
            result.error("picker", null, null)
        }
    }

    fun result(code: Int, uri: Uri?) {
        if (code != request) return
        val callback = pending ?: return
        val decodeLyrics = lyric
        val text = export
        export = null
        pending = null
        if (uri == null) return callback.success(null)
        run(callback) {
            val resolver = activity.contentResolver
            if (text != null) {
                checkNotNull(resolver.openOutputStream(uri, "wt")).bufferedWriter().use { it.write(text) }
                true
            } else {
                val bytes = ByteArrayOutputStream()
                checkNotNull(resolver.openInputStream(uri)).use { input ->
                    val buffer = ByteArray(8192)
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        require(bytes.size() + n <= 8 * 1024 * 1024)
                        bytes.write(buffer, 0, n)
                    }
                }
                val path = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull() ?: uri.lastPathSegment.orEmpty()
                if (decodeLyrics) LyricTags.decode(bytes.toByteArray()) else {
                    val name = runCatching {
                        resolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)
                            ?.use { if (it.moveToFirst()) it.getString(0) else null }
                    }.getOrNull()
                    mapOf("path" to path, "displayName" to name, "bytes" to bytes.toByteArray())
                }
            }
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method in listOf("import","export","importLyrics")) {
                if (pending == null) lyric = call.method == "importLyrics"
                pick(result, call.argument<String>("text"), call.argument<String>("name"))
                return@setMethodCallHandler
            }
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
            run(result, operation)
        }
    }

    private fun run(result: MethodChannel.Result, operation: () -> Any?) {
        executor.execute {
            try {
                val value = operation()
                activity.runOnUiThread { if (!closed) result.success(value) }
            } catch (_: Exception) {
                activity.runOnUiThread { if (!closed) result.error("playlist_storage", null, null) }
            }
        }
    }

    fun close() {
        pending?.error("closed", null, null)
        pending = null
        closed = true
        channel.setMethodCallHandler(null)
        executor.shutdown()
    }
}
