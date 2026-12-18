package com.sphereticx.miusicx

import android.content.Context
import android.util.AtomicFile
import io.flutter.plugin.common.*
import java.io.*
import java.security.MessageDigest

/** One recency index for regenerable resources only. All callers run off the UI thread. */
internal class ResourceCache private constructor(app: Context) {
    private val prefs = app.getSharedPreferences("cache_limits", 0)
    private val directories = mapOf(
        "covers" to File(app.filesDir, "covers_v1"),
        "queries" to File(app.filesDir, "lookup_v1"),
        "images" to File(app.filesDir, "remote_images_v1"),
        "collages" to File(app.filesDir, "collages_v1")
    )
    private val entries = linkedMapOf<File, Long>()
    private var total = 0L
    private val limit get() = prefs.getInt("limit", 250)
    private val automatic get() = prefs.getBoolean("automatic", true)

    init {
        val name = Regex("[0-9a-f]{64}(-[0-9]+)?")
        directories.values.flatMap { it.listFiles().orEmpty().asList() }
            .filter { it.name.matches(name) && it.isFile }
            .sortedBy { it.lastModified() }.forEach { record(it) }
        trim()
    }

    private fun record(file: File) {
        total -= entries.remove(file) ?: 0L
        val size = file.length()
        entries[file] = size
        total += size
    }

    @Synchronized fun touch(file: File) {
        val size = entries.remove(file)
        if (size == null) record(file) else entries[file] = size
        val now = System.currentTimeMillis()
        if (now - file.lastModified() > 60000) file.setLastModified(now)
    }

    @Synchronized fun written(file: File) {
        record(file)
        trim()
    }

    @Synchronized fun discard(file: File) {
        AtomicFile(file).delete()
        if (!file.exists()) total -= entries.remove(file) ?: 0L
    }

    private fun trim(clear: Boolean = false) {
        if (!clear && (!automatic || limit == 0)) return
        val budget = if (clear) 0L else limit * 1024L * 1024
        val cursor = entries.iterator()
        while ((clear || total > budget) && cursor.hasNext()) {
            val (file, size) = cursor.next()
            AtomicFile(file).delete()
            if (!file.exists()) {
                total -= size
                cursor.remove()
            }
        }
    }

    @Synchronized fun handle(call: MethodCall): Any? {
        when (call.method) {
            "read", "write", "remove" -> {
                val category = requireNotNull(call.argument<String>("category"))
                require(category in listOf("queries", "images", "collages"))
                val key = requireNotNull(call.argument<String>("key"))
                val maximum = if(category=="images") 16000000 else 6000000
                val file = File(directories.getValue(category), digest(key))
                if (call.method == "remove") {
                    discard(file)
                    return null
                }
                val atomic = AtomicFile(file)
                if (call.method == "read") {
                    if (!file.exists()) return null
                    return try {
                        require(file.length() in 9L..(maximum+8L))
                        val data = atomic.readFully()
                        val expires = java.nio.ByteBuffer.wrap(data).long
                        if (expires > 0 && expires <= System.currentTimeMillis()) {
                            discard(file)
                            null
                        } else {
                            touch(file)
                            if (category == "collages") data.copyOfRange(8, data.size) else data
                        }
                    } catch (_: Exception) { discard(file); null }
                }
                val bytes = requireNotNull(call.argument<ByteArray>("bytes"))
                require(bytes.size in 1..maximum)
                file.parentFile!!.mkdirs()
                val output = atomic.startWrite()
                try {
                    DataOutputStream(output).writeLong(call.argument<Number>("expires")!!.toLong())
                    output.write(bytes)
                    atomic.finishWrite(output)
                    written(file)
                } catch (e: Exception) { atomic.failWrite(output); throw e }
                return null
            }
            "configure" -> {
                val value = requireNotNull(call.argument<Int>("limit"))
                require(value in listOf(100,250,500,1024,0))
                check(prefs.edit().putInt("limit",value)
                    .putBoolean("automatic",call.argument<Boolean>("automatic")==true).commit())
                trim()
            }
            "clear" -> { trim(true); check(entries.isEmpty()) }
            "stats" -> Unit
            else -> error("Unknown cache operation")
        }
        val sizes = directories.mapValues { (_, dir) ->
            entries.entries.sumOf { if (it.key.parentFile == dir) it.value else 0L }
        }
        return sizes + mapOf("total" to total, "limit" to limit, "automatic" to automatic)
    }

    companion object {
        private var instance: ResourceCache? = null
        @Synchronized fun of(context: Context): ResourceCache =
            instance ?: ResourceCache(context.applicationContext).also { instance = it }

        fun digest(key: String): String {
            val hash = MessageDigest.getInstance("SHA-256").digest(key.toByteArray())
            val hex = "0123456789abcdef"
            return buildString(64) {
                for (b in hash) {
                    append(hex[(b.toInt() ushr 4) and 15])
                    append(hex[b.toInt() and 15])
                }
            }
        }

        fun attach(context: Context, messenger: BinaryMessenger) =
            MethodChannel(messenger, "com.sphereticx.miusicx/cache",
                StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue()).apply {
                setMethodCallHandler { call, result ->
                    try { result.success(of(context).handle(call)) }
                    catch (_: Exception) { result.error("cache", "No se pudo gestionar la caché", null) }
                }
            }
    }
}
