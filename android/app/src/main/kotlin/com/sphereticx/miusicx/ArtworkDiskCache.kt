package com.sphereticx.miusicx

import android.content.Context
import android.net.Uri
import android.util.AtomicFile
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.security.MessageDigest

internal data class ArtworkStamp(val modified: Long, val size: Long) {
    val reliable get() = modified > 0 && size >= 0
}

internal data class CachedArtwork(val bytes: ByteArray?, val year: Int?, val palette: List<Int> = emptyList())

internal class ArtworkDiskCache private constructor(context: Context) {
    private val directory = File(context.filesDir, "covers_v1")
    private val entries = linkedMapOf<File, Long>()
    private var totalBytes = 0L

    init {
        directory.listFiles().orEmpty().filter { it.name.matches(entryName) }
            .sortedBy { it.lastModified() }.forEach {
                val size = it.length()
                entries[it] = size
                totalBytes += size
            }
        trim()
    }

    fun key(uri: Uri, stamp: ArtworkStamp): String {
        val input = "$uri\n${stamp.modified}\n${stamp.size}"
        val hash = MessageDigest.getInstance("SHA-256").digest(input.toByteArray())
        return buildString(hash.size * 2) {
            for (byte in hash) {
                append(hex[(byte.toInt() ushr 4) and 15])
                append(hex[byte.toInt() and 15])
            }
        }
    }

    @Synchronized
    fun read(key: String, side: Int): CachedArtwork? {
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
            AtomicFile(file).delete()
            totalBytes -= entries.remove(file) ?: 0L
        } else {
            // Keep frequent hits cheap while preserving approximate recency across restarts.
            val now = System.currentTimeMillis()
            if (now - file.lastModified() > TOUCH_INTERVAL_MS) file.setLastModified(now)
            entries.remove(file)?.let { entries[file] = it }
        }
        return result
    }

    @Synchronized
    fun write(key: String, side: Int, image: CachedArtwork) {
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
            totalBytes -= entries.remove(file) ?: 0L
            val size = file.length()
            entries[file] = size
            totalBytes += size
            trim()
        }
    }

    private fun trim() {
        if (entries.size <= MAX_ENTRIES && totalBytes <= MAX_BYTES) return
        val oldest = entries.entries.iterator()
        while ((entries.size > MAX_ENTRIES || totalBytes > MAX_BYTES) && oldest.hasNext()) {
            val (file, size) = oldest.next()
            if (file.delete() || !file.exists()) {
                totalBytes -= size
                oldest.remove()
            }
        }
    }

    companion object {
        private const val MAX_ENTRIES = 2000
        private const val MAX_BYTES = 96L * 1024 * 1024
        private const val MAX_IMAGE_BYTES = 2 * 1024 * 1024
        private const val TOUCH_INTERVAL_MS = 6 * 60 * 60 * 1000L
        private const val hex = "0123456789abcdef"
        private val entryName = Regex("[0-9a-f]{64}-[0-9]+")
        private var instance: ArtworkDiskCache? = null

        @Synchronized
        fun of(context: Context): ArtworkDiskCache =
            instance ?: ArtworkDiskCache(context.applicationContext).also { instance = it }
    }
}
