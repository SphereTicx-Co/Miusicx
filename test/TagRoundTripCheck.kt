package com.sphereticx.miusicx

import java.io.ByteArrayOutputStream

// Synthetic metadata regions only. No document permissions or real songs.
fun main() {
    val fields = mapOf("title" to "Canción • 東京", "artist" to "Jesse & Joy", "isrc" to "USABC1234567")
    for (format in listOf("ID3v3", "ID3v4", "FLAC")) {
        val old = if (format == "FLAC") {
            "fLaC".toByteArray() + byteArrayOf(0,0,0,34) + ByteArray(34) +
                byteArrayOf(4,0,0,8) + ByteArray(8) + byteArrayOf(-127,0,2,0) + ByteArray(512)
        } else {
            "ID3".toByteArray() + byteArrayOf(format.last().digitToInt().toByte(),0,0,0,0,4,0) + ByteArray(512)
        }
        fun update(data: ByteArray, values: Map<String,String>) = if (format == "FLAC")
            FlacTags.edit(data, values, null, null, ByteArrayOutputStream())
        else TagWriter.id3(data, values, null, null, ByteArrayOutputStream())
        val changed = update(old, fields)
        check(changed.size == old.size && !changed.contentEquals(old))
        check(changed.contentEquals(update(changed, fields)))
        val ids = mutableMapOf<String,String>()
        LyricTags.read(changed.inputStream(), ids)
        check(ids["isrc"] == fields["isrc"])
        check(runCatching { update(changed, mapOf("album" to "x".repeat(2048))) }.isFailure)
        println("$format OK")
    }
}
