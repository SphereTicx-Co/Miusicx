package com.sphereticx.miusicx

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.CancellationSignal
import android.provider.DocumentsContract
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

internal class MusicLibraryChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val onFolderRemoved: (String) -> Unit,
) {
    private val channel = MethodChannel(messenger, "com.sphereticx.miusicx/music_library")
    private val executor = Executors.newSingleThreadExecutor()
    private val thumbnails = Executors.newFixedThreadPool(2)
    private val cancellation = CancellationSignal()
    private val library = SafMusicLibrary(activity.applicationContext, cancellation)
    private var pendingPicker: MethodChannel.Result? = null
    @Volatile private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "albumGrid" -> {
                    val prefs = activity.getSharedPreferences("library_view", 0)
                    (call.arguments as? Boolean)?.let { prefs.edit().putBoolean("grid", it).apply() }
                    result.success(prefs.getBoolean("grid", true))
                }
                "scan" -> {
                    val revision = call.argument<Int>("revision")
                    runAsync(result, "scan_failed", onSuccess = library::saveTagCache) { library.scan(revision) }
                }
                "activity" -> runAsync(result, "activity_failed", work = library::activity)
                "artwork" -> {
                    val uri = call.argument<String>("uri")?.let(Uri::parse)
                    val sharp = call.argument<Boolean>("sharp") == true
                    val modified = call.argument<Number>("modified")?.toLong()
                    val size = call.argument<Number>("size")?.toLong()
                    val stamp = if (modified != null && size != null) ArtworkStamp(modified, size) else null
                    if (uri == null) {
                        result.success(null)
                    } else {
                        thumbnails.execute {
                            val bytes = runCatching {
                                PlaybackArtwork.listThumbnail(activity.applicationContext, uri, sharp, stamp)
                            }.getOrNull()
                            if (!closed) result.success(bytes)
                        }
                    }
                }
                "pickFolder" -> pickFolder(result)
                "removeFolder" -> {
                    val uri = call.argument<String>("uri")
                    if (uri == null) {
                        result.error("invalid_folder", null, null)
                    } else {
                        runAsync(result, "remove_failed") {
                            library.remove(uri)
                            onFolderRemoved(uri)
                            null
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun pickFolder(result: MethodChannel.Result) {
        if (pendingPicker != null) {
            result.error("picker_busy", null, null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            putExtra(Intent.EXTRA_LOCAL_ONLY, true)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        pendingPicker = result
        try {
            activity.startActivityForResult(intent, PICK_FOLDER)
        } catch (_: RuntimeException) {
            pendingPicker = null
            result.error("picker_failed", null, null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK_FOLDER) return
        val result = pendingPicker ?: return
        pendingPicker = null
        if (resultCode != Activity.RESULT_OK) {
            result.success(false)
            return
        }
        val uri = data?.data
        val flags = data?.flags ?: 0
        if (uri == null || uri.scheme != "content" || !DocumentsContract.isTreeUri(uri) ||
            (flags and Intent.FLAG_GRANT_READ_URI_PERMISSION) == 0
        ) {
            result.error("folder_access_failed", null, null)
            return
        }
        runAsync(result, "folder_access_failed") {
            library.add(uri)
            true
        }
    }

    private fun runAsync(
        result: MethodChannel.Result,
        error: String,
        onSuccess: (() -> Unit)? = null,
        work: () -> Any?,
    ) {
        executor.execute {
            val value = try {
                work()
            } catch (_: Exception) {
                if (!closed) result.error(error, null, null)
                return@execute
            }
            if (!closed) result.success(value)
            onSuccess?.invoke()
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        pendingPicker?.success(false)
        pendingPicker = null
        cancellation.cancel()
        executor.shutdownNow()
        thumbnails.shutdownNow()
    }

    private companion object {
        const val PICK_FOLDER = 1201
    }
}
