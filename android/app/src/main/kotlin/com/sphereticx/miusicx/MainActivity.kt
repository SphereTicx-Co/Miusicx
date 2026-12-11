package com.sphereticx.miusicx

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var musicLibrary: MusicLibraryChannel? = null
    private var playback: LocalPlaybackChannel? = null
    private var artistPortraits: ArtistPortraitChannel? = null
    private var playlists: PlaylistChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val player = LocalPlaybackChannel(this, messenger)
        playback = player
        musicLibrary = MusicLibraryChannel(this, messenger, player::forgetTree)
        playlists = PlaylistChannel(this, messenger)
        artistPortraits = ArtistPortraitChannel(this, messenger)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        musicLibrary?.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        musicLibrary?.close()
        musicLibrary = null
        playback?.close()
        playback = null
        playlists?.close()
        playlists = null
        artistPortraits?.close()
        artistPortraits = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
