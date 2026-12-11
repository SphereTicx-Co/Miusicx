package com.sphereticx.miusicx

import android.content.Context
import android.graphics.BitmapFactory
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.text.Html
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.text.Normalizer
import java.util.Locale
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

internal class ArtistPortraitChannel(context: Context, messenger: BinaryMessenger) {
    private val app = context.applicationContext
    private val preferences = app.getSharedPreferences("artist_portraits", Context.MODE_PRIVATE)
    private val directory = File(app.filesDir, "artist_portraits")
    private val connectivity = app.getSystemService(ConnectivityManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private val worker = ThreadPoolExecutor(1, 1, 0, TimeUnit.SECONDS, ArrayBlockingQueue(20))
    private val channel = MethodChannel(messenger, "com.sphereticx.miusicx/artist_portraits")
    @Volatile private var closed = false
    private var retryAfter = 0L

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "enabled" -> result.success(downloadsEnabled())
                "setEnabled" -> {
                    preferences.edit().putBoolean("enabled", call.arguments == true).apply()
                    result.success(null)
                }
                "portrait" -> {
                    val name = call.arguments as? String
                    if (name.isNullOrBlank() || name.length > 120 || name == "Artista desconocido") {
                        result.success(null)
                    } else {
                        try {
                            worker.execute {
                                val portrait = runCatching { portrait(name.trim()) }.getOrNull()
                                main.post { if (!closed) result.success(portrait) }
                            }
                        } catch (_: RejectedExecutionException) {
                            result.success(null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun downloadsEnabled() = preferences.getBoolean("enabled", false)

    private fun portrait(name: String): Map<String, Any>? {
        val key = MessageDigest.getInstance("SHA-256").digest(identity(name).toByteArray())
            .joinToString("") { "%02x".format(it.toInt() and 255) }
        val cached = AtomicFile(File(directory, key))
        val now = System.currentTimeMillis()
        val existing = runCatching { readCached(cached) }.getOrNull()
        val previous = existing?.info
        val previousBytes = existing?.bytes
        val fallback = if (previous != null && previousBytes != null) previous.toMessage(previousBytes) else null
        if ((existing != null && now < existing.checkAfter) || !online() || now < retryAfter) return fallback

        try {
            val info = findPortrait(name) ?: return writeMiss(cached, now)
            val sameImage = previous?.source == info.source && info.revision.isNotEmpty() &&
                previous?.revision == info.revision && previousBytes != null
            val bytes = if (sameImage) requireNotNull(previousBytes)
                else download(info.thumbnail, MAX_IMAGE, thumbnailHosts)
            if (!sameImage) {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                if (bounds.outWidth !in 1..1024 || bounds.outHeight !in 1..4096) {
                    return writeMiss(cached, now)
                }
            }
            cache(cached, JSONObject().put("credit", info.credit).put("license", info.license)
                .put("source", info.source).put("revision", info.revision)
                .put("checkAfter", now + TimeUnit.DAYS.toMillis(30)), bytes)
            return info.toMessage(bytes)
        } catch (_: IOException) {
            retryAfter = now + TimeUnit.MINUTES.toMillis(2)
            return fallback
        } catch (_: org.json.JSONException) {
            retryAfter = now + TimeUnit.MINUTES.toMillis(2)
            return fallback
        }
    }

    private fun writeMiss(file: AtomicFile, now: Long): Map<String, Any>? {
        cache(file, JSONObject().put("expires", now + TimeUnit.DAYS.toMillis(30)), null)
        return null
    }

    private fun readCached(file: AtomicFile): CachedPortrait {
        return file.openRead().buffered().use { input ->
            if (file.baseFile.length() > MAX_IMAGE + MAX_METADATA) throw IOException("Invalid cache size")
            val data = input.readBytes()
            val separator = data.indexOf(10)
            if (separator !in 1..MAX_METADATA || data.size > MAX_IMAGE + MAX_METADATA) {
                throw IOException("Invalid portrait cache")
            }
            val metadata = JSONObject(String(data, 0, separator, Charsets.UTF_8))
            val expires = metadata.optLong("expires")
            if (expires != 0L) CachedPortrait(expires, null, null)
            else CachedPortrait(
                metadata.optLong("checkAfter", file.baseFile.lastModified() + TimeUnit.DAYS.toMillis(30)),
                Portrait("", metadata.getString("credit"), metadata.getString("license"),
                    metadata.getString("source"), metadata.optString("revision")),
                data.copyOfRange(separator + 1, data.size),
            )
        }
    }

    private fun cache(file: AtomicFile, metadata: JSONObject, bytes: ByteArray?) {
        runCatching {
            directory.mkdirs()
            val stream = file.startWrite()
            try {
                stream.write((metadata.toString() + "\n").toByteArray())
                if (bytes != null) stream.write(bytes)
                file.finishWrite(stream)
            } catch (error: IOException) {
                file.failWrite(stream)
                throw error
            }
            val files = directory.listFiles { item -> item.name.matches(cacheName) }.orEmpty()
            var size = files.sumOf { it.length() }
            var excess = files.size - 512
            if (excess > 0 || size > CACHE_BUDGET) {
                for (oldest in files.sortedBy { it.lastModified() }) {
                    if (excess <= 0 && size <= CACHE_BUDGET) break
                    val length = oldest.length()
                    if (oldest != file.baseFile && oldest.delete()) {
                        size -= length
                        excess--
                    }
                }
            }
        }
    }

    private fun findPortrait(name: String): Portrait? {
        val searchedName = identity(name)
        val results = api("www.wikidata.org", mapOf(
            "action" to "wbsearchentities", "search" to name, "language" to "es",
            "uselang" to "es", "type" to "item", "limit" to "25",
        ))
        fun exactMatch(item: JSONObject) = identity(item.optString("label")) == searchedName ||
            identity(item.optJSONObject("match")?.optString("text").orEmpty()) == searchedName
        val ranked = results.getJSONArray("search")
        // If exact hits reach the end of the page, another match may be unlisted.
        if (results.has("search-continue") && ranked.optJSONObject(ranked.length() - 1)?.let(::exactMatch) == true) {
            return null
        }
        val ids = ranked.objects().filter(::exactMatch)
            .mapNotNull { it.optString("id").takeIf(itemId::matches) }.distinct().toList()
        if (ids.isEmpty()) return null
        val entities = api("www.wikidata.org", mapOf(
            "action" to "wbgetentities", "ids" to ids.joinToString("|"), "props" to "claims",
        )).getJSONObject("entities")
        val artist = ids.mapNotNull { entities.optJSONObject(it)?.optJSONObject("claims") }
            .filter { values(it, "P434").any { value -> value is String && musicBrainzId.matches(value) } }
            .singleOrNull() ?: return null
        // P18 identifies the portrait for this exact, independently catalogued artist.
        val file = values(artist, "P18").filterIsInstance<String>().firstOrNull() ?: return null
        if (file.length > 240 || '|' in file) return null
        val info = api("commons.wikimedia.org", mapOf(
            "action" to "query", "titles" to "File:$file", "prop" to "imageinfo",
            "iiprop" to "url|extmetadata|mime|sha1", "iiurlwidth" to "250",
            "iiextmetadatafilter" to "Artist|Credit|Attribution|AttributionRequired|LicenseShortName|LicenseUrl|Restrictions",
        )).getJSONObject("query").getJSONArray("pages").objects().singleOrNull()
            ?.optJSONArray("imageinfo")?.optJSONObject(0) ?: return null
        if (info.optString("mime") !in rasterTypes) return null
        val metadata = info.getJSONObject("extmetadata")
        fun field(key: String) = metadata.optJSONObject(key)?.optString("value").orEmpty()
        fun plain(key: String) = Html.fromHtml(field(key), Html.FROM_HTML_MODE_COMPACT).toString().trim()
        val licenseUrl = field("LicenseUrl").trimEnd('/').replace("http://", "https://")
        val cc = attributedLicense.matchEntire(licenseUrl)
        val license = when {
            cc != null -> "CC ${cc.groupValues[1].uppercase(Locale.ROOT)} ${cc.groupValues[2]}"
            licenseUrl == "https://creativecommons.org/publicdomain/zero/1.0" -> "CC0 1.0"
            licenseUrl == "https://creativecommons.org/publicdomain/mark/1.0" -> "Dominio público"
            else -> return null
        }
        if (field("Restrictions").isNotBlank()) return null
        val creator = plain("Artist")
        val attribution = plain("Attribution")
        val credit = listOf(creator, attribution, plain("Credit")).filter(String::isNotBlank)
            .distinct().joinToString("\n")
        if (credit.length > 1000 || (license.startsWith("CC BY") && creator.isBlank() && attribution.isBlank())) {
            return null
        }
        val source = info.optString("descriptionurl")
        val parsedSource = Uri.parse(source)
        if (parsedSource.scheme != "https" || parsedSource.host != "commons.wikimedia.org" || source.length > 1500) {
            return null
        }
        val thumbnail = info.optString("thumburl").ifEmpty { return null }
        return Portrait(thumbnail, credit, "$license · $licenseUrl", source, info.optString("sha1"))
    }

    private fun values(claims: JSONObject, property: String) =
        (claims.optJSONArray(property) ?: JSONArray()).objects()
            .filter { it.optString("rank") != "deprecated" }
            .sortedByDescending { it.optString("rank") == "preferred" }
            .mapNotNull { it.optJSONObject("mainsnak")?.optJSONObject("datavalue")?.opt("value") }

    private fun api(host: String, parameters: Map<String, String>): JSONObject {
        val url = Uri.Builder().scheme("https").authority(host).path("/w/api.php")
            .appendQueryParameter("format", "json")
            .appendQueryParameter("formatversion", "2")
            .appendQueryParameter("maxlag", "5")
        parameters.forEach { (key, value) -> url.appendQueryParameter(key, value) }
        val payload = JSONObject(String(download(url.build().toString(), MAX_JSON, setOf(host)), Charsets.UTF_8))
        if (payload.has("error")) throw IOException("Wikimedia API unavailable")
        return payload
    }

    private fun online(): Boolean {
        if (closed || !downloadsEnabled() || Thread.currentThread().isInterrupted) return false
        return connectivity?.getNetworkCapabilities(connectivity.activeNetwork)
            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
    }

    private fun download(value: String, limit: Int, hosts: Set<String>): ByteArray {
        if (!online()) throw IOException("Offline")
        val url = URL(value)
        if (url.protocol != "https" || url.host !in hosts || url.port != -1 || url.userInfo != null) {
            throw IOException("Unexpected Wikimedia URL")
        }
        val connection = (url.openConnection() as HttpURLConnection).apply {
            instanceFollowRedirects = false
            connectTimeout = 3500
            readTimeout = 3500
            setRequestProperty("User-Agent", "Miusicx/0.2 (https://github.com/SphereTicx-Co/Miusicx)")
        }
        try {
            if (connection.responseCode != 200 || connection.contentLength > limit) {
                throw IOException("Wikimedia request failed")
            }
            val output = ByteArrayOutputStream()
            connection.inputStream.use { input ->
                val chunk = ByteArray(8192)
                while (true) {
                    val count = input.read(chunk)
                    if (count < 0) break
                    if (output.size() + count > limit) throw IOException("Response too large")
                    output.write(chunk, 0, count)
                }
            }
            return output.toByteArray()
        } finally {
            connection.disconnect()
        }
    }

    private fun identity(name: String) =
        Normalizer.normalize(name.trim(), Normalizer.Form.NFC).lowercase(Locale.ROOT)

    private fun JSONArray.objects(): Sequence<JSONObject> =
        (0 until length()).asSequence().mapNotNull(::optJSONObject)

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        worker.shutdownNow()
    }

    private data class CachedPortrait(val checkAfter: Long, val info: Portrait?, val bytes: ByteArray?)

    private data class Portrait(
        val thumbnail: String,
        val credit: String,
        val license: String,
        val source: String,
        val revision: String,
    ) {
        fun toMessage(bytes: ByteArray) = mapOf(
            "bytes" to bytes, "credit" to credit, "license" to license, "source" to source,
        )
    }

    private companion object {
        const val MAX_JSON = 1024 * 1024
        const val MAX_IMAGE = 256 * 1024
        const val MAX_METADATA = 8192
        const val CACHE_BUDGET = 32 * 1024 * 1024
        val itemId = Regex("Q[1-9][0-9]*")
        val musicBrainzId = Regex("[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")
        val attributedLicense =
            Regex("""https://creativecommons[.]org/licenses/(by|by-sa)/(2[.]0|2[.]5|3[.]0|4[.]0)""")
        val thumbnailHosts = setOf("thumb.wikimedia.org", "upload.wikimedia.org")
        val cacheName = Regex("[0-9a-f]{64}")
        val rasterTypes = setOf("image/jpeg", "image/png", "image/webp")
    }
}
