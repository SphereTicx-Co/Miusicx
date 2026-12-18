package com.sphereticx.miusicx

fun main() {
    for (dynamic in listOf(false, true)) {
        val order = PlaybackOrder()
        order.setDynamic(dynamic, 0)
        order.reset(3, 0)
        order.append(listOf(3, 4), 0, next = true)
        order.changeShuffle(true, 5, 0)
        check(order.next(0, false) == 3) { "Play next lost on shuffle: ${order.indices}" }
        order.changeShuffle(false, 5, 3)
        check(order.next(3, true) == 4)
        check(order.indices.sorted() == (0..4).toList())
        order.repeat = RepeatMode.ONE
        check(order.next(4, true) == 4)
        order.repeat = RepeatMode.ALL
        check(order.next(order.indices.last(), true) == order.indices.first())
    }
    println("OK play next, shuffle, repeat")
}
