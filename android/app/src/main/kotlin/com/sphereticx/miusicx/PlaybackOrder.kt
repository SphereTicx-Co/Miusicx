package com.sphereticx.miusicx

internal enum class RepeatMode { OFF, ONE, ALL }

internal class PlaybackOrder {
    var repeat = RepeatMode.OFF
    var shuffled = false
        private set
    var indices = emptyList<Int>()
        private set

    private var dynamic = true
    val live get() = dynamic && shuffled
    var history = emptyList<Int>()
        private set
    var branch: Int? = null
        private set
    var discarded = emptyList<Int>()
        private set
    var manual = emptyList<Int>()
        private set

    fun setDynamic(enabled: Boolean, active: Int) {
        if (dynamic == enabled) return
        dynamic = enabled
        if (shuffled) changeOrder(indices.size, active)
    }

    fun append(added: List<Int>, active: Int, next: Boolean = false) {
        if (next) {
            manual = added + manual
            indices = indices.toMutableList().apply { addAll(indexOf(active) + 1, added) }
            return
        }
        indices = indices + added
        if (live && manual.isNotEmpty()) manual = manual + added
    }

    private fun changeOrder(count: Int, active: Int) {
        val pending = manual.filter { it != active && it in 0 until count }
        reset(count, active)
        manual = pending
        if (pending.isNotEmpty()) {
            val ids = pending.toSet()
            indices = indices.filterNot { it in ids }.toMutableList().apply {
                addAll(indexOf(active) + 1, pending)
            }
        }
    }

    fun reset(count: Int, active: Int, shuffled: Boolean = this.shuffled) {
        history = emptyList()
        branch = null
        discarded = emptyList()
        manual = emptyList()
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
        changeOrder(count, active)
    }

    fun restore(shuffled: Boolean, repeat: RepeatMode, indices: List<Int>,
                history: List<Int> = emptyList(), branch: Int? = null, discarded: List<Int> = emptyList(), manual: List<Int> = emptyList(),
                dynamic: Boolean = true) {
        this.dynamic = dynamic
        this.history = history
        this.branch = branch
        this.discarded = discarded
        this.manual = manual
        this.shuffled = shuffled
        this.repeat = repeat
        this.indices = indices
    }

    fun move(from: Int, to: Int, active: Int) {
        indices = indices.toMutableList().apply { add(to, removeAt(from)) }
        val upcoming = indices.drop(indices.indexOf(active) + 1)
        manual = if (live) upcoming else upcoming.takeWhile(manual.toSet()::contains)
    }

    fun remap(remaining: Map<Int, Int>) {
        history = history.mapNotNull(remaining::get)
        branch = branch?.let(remaining::get)
        discarded = discarded.mapNotNull(remaining::get)
        manual = manual.mapNotNull(remaining::get)
        indices = indices.mapNotNull(remaining::get)
    }

    fun canPrevious(active: Int) =
        if (live) history.isNotEmpty() else indices.indexOf(active) > 0 || (active in indices && repeat == RepeatMode.ALL && indices.size > 1)

    fun canNext(active: Int) = indices.indexOf(active).let {
        it >= 0 && (it < indices.lastIndex || (repeat == RepeatMode.ALL && indices.size > 1))
    }

    fun previous(active: Int): Int? {
        if (!canPrevious(active)) return null
        if (live) {
            val target = history.last()
            history = history.dropLast(1)
            branch = active
            discarded = (discarded - active) + active
            // Keep the visited prefix, return the abandoned branch to the pool.
            val slot = indices.indexOf(active)
            indices = indices.take(slot).filterNot { it == target } + target +
                indices.drop(slot + 1).filterNot { it == target } + active
            return target
        }
        return indices.getOrElse(indices.indexOf(active) - 1) { indices.last() }
    }

    fun select(active: Int, target: Int) {
        if (target in manual) manual = manual - target
        if (!live || target == active) return
        history = (history + active).takeLast(maxOf(512, indices.size))
        branch = null
        discarded = discarded - target
        val insert = indices.indexOf(active) + 1
        indices = indices.take(insert).filterNot { it == target } + target +
            indices.drop(insert).filterNot { it == target }
    }

    fun next(active: Int, automatic: Boolean, sameSong: (Int, Int) -> Boolean = { a, b -> a == b }): Int? {
        val current = indices.indexOf(active)
        if (current < 0) return null
        if (automatic && repeat == RepeatMode.ONE) return active
        if (live && indices.size > 1) {
            if (current == indices.lastIndex) {
                if (repeat != RepeatMode.ALL) return null
                val cycle = indices.dropLast(1).shuffled()
                val target = cycle.firstOrNull { !sameSong(active, it) } ?: cycle.first()
                history = (history + active).takeLast(maxOf(512, indices.size))
                discarded = emptyList()
                indices = listOf(target) + (cycle - target) + active
                return target
            }
            val pool = indices.subList(current + 1, indices.size)
            val branch = this.branch
            val seen = discarded.toHashSet()
            fun alternative(id: Int) = !sameSong(active, id) && (branch == null || !sameSong(branch, id))
            val target = manual.firstOrNull()
                ?: pool.filter { it !in seen && alternative(it) }.randomOrNull()
                ?: pool.filter(::alternative).randomOrNull()
                ?: (if (branch != null) indices.filter(::alternative).randomOrNull() else null)
                ?: pool.firstOrNull { !sameSong(active, it) }
                ?: pool.first()
            select(active, target)
            return target
        }
        if (current < indices.lastIndex) {
            val target = indices[current + 1]
            select(active, target)
            return target
        }
        if (repeat != RepeatMode.ALL || (!automatic && indices.size < 2)) return null
        return indices.firstOrNull()
    }
}
