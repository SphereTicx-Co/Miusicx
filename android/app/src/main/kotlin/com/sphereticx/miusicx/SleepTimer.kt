package com.sphereticx.miusicx

internal class SleepTimer {
    private var deadline = 0L
    var songs = 0
        private set
    var fade = 0
        private set
    val timed get() = deadline != 0L

    fun set(now: Long, minutes: Int = 0, count: Int = 0, seconds: Int = 0) {
        deadline = if (minutes in 1..1440) now + minutes * 60000L else 0L
        songs = if (!timed) count.coerceIn(0, 999) else 0
        fade = if (seconds in listOf(5, 10, 30)) seconds else 0
    }

    fun remaining(now: Long) = (deadline - now).coerceAtLeast(0)
    fun complete(): Boolean {
        if (songs == 0) return false
        songs--
        return songs == 0
    }

    fun gain(now: Long, position: Int, duration: Int): Float {
        if (fade == 0) return 1f
        val left = when {
            timed -> remaining(now)
            songs == 1 && duration > 0 -> (duration - position).toLong()
            else -> return 1f
        }
        return (left / (fade * 1000f)).coerceIn(0f, 1f)
    }
}
