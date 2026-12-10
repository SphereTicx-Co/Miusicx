package com.sphereticx.miusicx

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper

internal class PlaybackAudioFocus(
    context: Context,
    private val attributes: AudioAttributes,
    private val worker: Handler,
    private val onChange: (Int) -> Unit,
) {
    private val audioManager = requireNotNull(context.getSystemService(AudioManager::class.java))
    private var release: (() -> Unit)? = null
    private var granted = false
    private var requestId = 0L
    val hasFocus get() = granted
    val hasRequest get() = release != null

    @Suppress("DEPRECATION")
    fun acquire(): Boolean {
        if (release != null) return granted
        val id = ++requestId
        val listener = AudioManager.OnAudioFocusChangeListener { change ->
            if (Looper.myLooper() == worker.looper) dispatch(id, change)
            else worker.post { dispatch(id, change) }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attributes)
                .setWillPauseWhenDucked(true)
                .setOnAudioFocusChangeListener(listener, worker)
                .build()
            granted = audioManager.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
            if (granted) release = { audioManager.abandonAudioFocusRequest(request) }
        } else {
            granted = audioManager.requestAudioFocus(
                listener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN,
            ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
            if (granted) release = { audioManager.abandonAudioFocus(listener) }
        }
        return granted
    }

    private fun dispatch(id: Long, change: Int) {
        if (id != requestId || release == null) return
        granted = change == AudioManager.AUDIOFOCUS_GAIN
        onChange(change)
    }

    fun abandon() {
        val cleanup = release
        release = null
        granted = false
        requestId++
        cleanup?.invoke()
    }
}
