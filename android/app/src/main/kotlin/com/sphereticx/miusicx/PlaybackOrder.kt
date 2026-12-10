package com.sphereticx.miusicx

internal enum class RepeatMode { OFF, ONE, ALL }

internal class PlaybackOrder {
    var repeat = RepeatMode.OFF
    var shuffled = false
        private set
    var indices = emptyList<Int>()
        private set

    fun reset(count: Int, active: Int, shuffled: Boolean = this.shuffled) {
        this.shuffled = shuffled
        indices = if (shuffled && active in 0 until count) {
            listOf(active) + (0 until count).filterNot { it == active }.shuffled()
        } else {
            (0 until count).toList()
        }
    }

    fun changeShuffle(enabled: Boolean, count: Int, active: Int) {
        if (shuffled == enabled) return
        shuffled = enabled
        reset(count, active)
    }

    fun restore(shuffled: Boolean, repeat: RepeatMode, indices: List<Int>) {
        this.shuffled = shuffled
        this.repeat = repeat
        this.indices = indices
    }

    fun remap(remaining: Map<Int, Int>) {
        indices = indices.mapNotNull(remaining::get)
    }

    fun canPrevious(active: Int) =
        indices.indexOf(active) > 0 || (active in indices && repeat == RepeatMode.ALL && indices.size > 1)

    fun canNext(active: Int) = indices.indexOf(active).let {
        it >= 0 && (it < indices.lastIndex || (repeat == RepeatMode.ALL && indices.size > 1))
    }

    fun previous(active: Int): Int? {
        if (!canPrevious(active)) return null
        return indices.getOrElse(indices.indexOf(active) - 1) { indices.last() }
    }

    fun next(active: Int, automatic: Boolean): Int? {
        val current = indices.indexOf(active)
        if (current < 0) return null
        if (automatic && repeat == RepeatMode.ONE) return active
        if (current < indices.lastIndex) return indices[current + 1]
        if (repeat != RepeatMode.ALL || (!automatic && indices.size < 2)) return null
        if (shuffled && indices.size > 1) {
            // Start the next cycle away from the most recently played tracks.
            val recent = indices.takeLast(minOf(3, indices.size / 2)).toSet()
            indices = indices.filterNot { it in recent }.shuffled() + recent.shuffled()
        }
        return indices.firstOrNull()
    }
}
