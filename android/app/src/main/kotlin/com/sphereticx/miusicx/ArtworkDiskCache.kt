package com.sphereticx.miusicx

import android.content.Context
import android.net.Uri
import android.util.AtomicFile
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File

internal data class ArtworkStamp(val modified: Long, val size: Long) {
    val reliable get() = modified > 0 && size >= 0
}

internal data class CachedArtwork(val bytes: ByteArray?, val year: Int?, val palette: List<Int> = emptyList())

internal class ArtworkDiskCache private constructor(context: Context) {
    private val directory = File(context.filesDir, "covers_v1")
    private val resources = ResourceCache.of(context)

    fun key(uri: Uri, stamp: ArtworkStamp): String =
        ResourceCache.digest("$uri\n${stamp.modified}\n${stamp.size}")

    @Synchronized
    fun read(key: String, side: Int): CachedArtwork? = synchronized(resources) {
        val file = File(directory, "$key-$side")
        if (!file.exists() && !File(directory, "${file.name}.bak").exists()) return null
        val result = runCatching {
            DataInputStream(AtomicFile(file).openRead().buffered()).use { stream ->
                val year = stream.readInt().takeIf { it > 0 }
                val colors = stream.readUnsignedByte()
                require(colors <= 2)
                val palette = List(colors) { stream.readInt() }
                val length = stream.readInt()
                require(length in 0..MAX_IMAGE_BYTES)
                val bytes = if (length == 0) null else ByteArray(length).also(stream::readFully)
                require(stream.read() == -1)
                CachedArtwork(bytes, year, palette)
            }
        }.getOrNull()
        if (result == null) {
            resources.discard(file)
        } else {
            resources.touch(file)
        }
        return result
    }

    @Synchronized
    fun write(key: String, side: Int, image: CachedArtwork) = synchronized(resources) {
        val bytes = image.bytes
        if (bytes != null && bytes.size > MAX_IMAGE_BYTES) return
        val file = File(directory, "$key-$side")
        val target = AtomicFile(file)
        runCatching {
            directory.mkdirs()
            val output = target.startWrite()
            try {
                val stream = DataOutputStream(output)
                stream.writeInt(image.year ?: 0)
                stream.writeByte(image.palette.size)
                image.palette.forEach(stream::writeInt)
                stream.writeInt(bytes?.size ?: 0)
                if (bytes != null) stream.write(bytes)
                target.finishWrite(output)
            } catch (error: Exception) {
                target.failWrite(output)
                throw error
            }
            resources.written(file)
        }
        Unit
    }

    companion object {
        private const val MAX_IMAGE_BYTES = 2 * 1024 * 1024
        private var instance: ArtworkDiskCache? = null

        @Synchronized
        fun of(context: Context): ArtworkDiskCache =
            instance ?: ArtworkDiskCache(context.applicationContext).also { instance = it }
    }
}
