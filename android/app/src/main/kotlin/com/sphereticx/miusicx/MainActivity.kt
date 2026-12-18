package com.sphereticx.miusicx

import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.widget.Toast
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun getDartEntrypointArgs(): List<String> =
        if (intent.action == Intent.ACTION_VIEW) listOf("temporary") else emptyList()

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null &&
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) openAudio(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openAudio(intent)
    }

    @Suppress("DEPRECATION")
    private fun openAudio(request: Intent) {
        if (request.action != Intent.ACTION_VIEW) return
        val uri = request.data ?: return
        if (uri.scheme !in setOf("file", "content")) return
        // A file:// intent cannot transfer a URI grant under scoped storage.
        val file = if (uri.scheme == "file") File(uri.path ?: return) else null
        if (file != null && !uri.authority.isNullOrEmpty()) return
        if (file != null && !file.canRead()) {
            val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "audio/*"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val root = Environment.getExternalStorageDirectory().path
                    val parent = file.parent.orEmpty()
                    val relative = listOf(root, "/sdcard").firstOrNull { parent.startsWith("$it/") }
                        ?.let { parent.removePrefix("$it/") }
                    if (relative != null && ".." !in relative.split('/')) {
                        putExtra(DocumentsContract.EXTRA_INITIAL_URI, DocumentsContract.buildDocumentUri(
                            "com.android.externalstorage.documents", "primary:$relative"))
                    }
                }
            }
            Toast.makeText(this, "Selecciona el audio para permitir su lectura.", Toast.LENGTH_SHORT).show()
            runCatching { startActivityForResult(picker, PICK_TEMPORARY) }.onFailure {
                Toast.makeText(this, "No se pudo abrir el selector de audio.", Toast.LENGTH_SHORT).show()
            }
            return
        }
        playback?.openAudio(uri)
    }

    private var cache: io.flutter.plugin.common.MethodChannel? = null
    private var songs: SongFiles? = null
    private var musicLibrary: MusicLibraryChannel? = null
    private var playback: LocalPlaybackChannel? = null
    private var playlists: PlaylistChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        cache = ResourceCache.attach(applicationContext, messenger)
        val player = LocalPlaybackChannel(this, messenger)
        playback = player
        songs = SongFiles(this, messenger, player::forgetSong)
        musicLibrary = MusicLibraryChannel(this, messenger, player::forgetTree)
        playlists = PlaylistChannel(this, messenger)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_TEMPORARY) {
            if (resultCode == RESULT_OK) data?.data?.takeIf { it.scheme == "content" }?.let { playback?.openAudio(it) }
            return
        }
        playlists?.result(requestCode, data?.data.takeIf { resultCode == RESULT_OK })
        songs?.result(requestCode,data?.data.takeIf {resultCode==RESULT_OK})
        musicLibrary?.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        cache?.setMethodCallHandler(null)
        songs?.close()
        musicLibrary?.close()
        musicLibrary = null
        playback?.close()
        playback = null
        playlists?.close()
        playlists = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        const val PICK_TEMPORARY = 8621
    }
}
