package com.sphereticx.miusicx

import android.content.*
import android.content.res.AssetFileDescriptor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import java.io.*
import java.util.UUID

class SongShareProvider : FileProvider() {
    override fun openTypedAssetFile(uri: Uri, mimeTypeFilter: String, opts: Bundle?,
                                    signal: CancellationSignal?): AssetFileDescriptor? {
        if (mimeTypeFilter.startsWith("image/")) {
            val name = uri.lastPathSegment.orEmpty()
            if (name.matches(Regex("[a-f0-9-]{36}\\.(mp3|flac)"))) {
                val preview = File(requireNotNull(context).cacheDir, "shared_audio/$name.jpg")
                if (preview.isFile) return AssetFileDescriptor(
                    ParcelFileDescriptor.open(preview, ParcelFileDescriptor.MODE_READ_ONLY), 0, preview.length())
            }
        }
        return super.openTypedAssetFile(uri, mimeTypeFilter, opts, signal)
    }
}

internal object SongShare {
    private fun folder(c: Context) = File(c.cacheDir, "shared_audio")

    fun clean(c: Context) {
        val cutoff = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
        folder(c).listFiles()?.forEach { if (it.isFile && it.lastModified() < cutoff) it.delete() }
    }

    fun prepare(c: Context, uri: Uri, call: MethodCall): Intent {
        clean(c)
        val songs = call.argument<List<Map<String,String?>>>("songs")
        if (!songs.isNullOrEmpty()) {
            val streams = ArrayList<Uri>()
            for (song in songs) {
                val source = Uri.parse(requireNotNull(song["uri"]))
                val tags = song.mapNotNull { (key,value) ->
                    if (key in listOf("title","artist","album") && !value.isNullOrBlank()) key to value else null
                }.toMap()
                streams.add(sharedUri(c, source, tags, c.contentResolver.getType(source) ?: "audio/*"))
            }
            return Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                type = "audio/*"
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, streams)
                clipData = ClipData.newRawUri("Miusicx", streams.first()).also { clip ->
                    streams.drop(1).forEach { clip.addItem(ClipData.Item(it)) }
                }
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        }
        val type = c.contentResolver.getType(uri)?.takeIf { it.startsWith("audio/") } ?: "audio/*"
        val tags = listOf("title","artist","album").mapNotNull { key ->
            call.argument<String>(key)?.takeIf { it.isNotBlank() }?.let { key to it }
        }.toMap()
        val label = tags.values.joinToString(" · ")
        val stream = sharedUri(c,uri,tags,type)
        return Intent(Intent.ACTION_SEND).apply {
            this.type = if (stream == uri) type else c.contentResolver.getType(stream) ?: type
            putExtra(Intent.EXTRA_STREAM,stream)
            putExtra(Intent.EXTRA_TITLE,label)
            putExtra(Intent.EXTRA_SUBJECT,label)
            if (label.isNotEmpty()) putExtra(Intent.EXTRA_TEXT,label)
            clipData = ClipData.newRawUri(label,stream)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
    }

    private fun sharedUri(c: Context, uri: Uri, tags: Map<String,String>, type: String): Uri {
        val custom = SongFiles.cover(c, uri) ?: return uri
        return try { copy(c,uri,custom,tags,type) } catch (_: IllegalArgumentException) { uri }
    }

    private fun copy(c: Context, uri: Uri, custom: ByteArray, tags: Map<String,String>, type: String): Uri {
        val input = DataInputStream(requireNotNull(c.contentResolver.openInputStream(uri)).buffered())
        input.use {
            fun read(n: Int) = ByteArray(n).also { input.readFully(it) }
            input.mark(10)
            val head = read(10)
            input.reset()
            val flac = String(head,0,4) == "fLaC"
            val id3 = String(head,0,3) == "ID3"
            if (!flac && type !in listOf("audio/mpeg","audio/mp3","audio/x-mp3")) return uri
            val bitmap = requireNotNull(BitmapFactory.decodeByteArray(custom,0,custom.size))
            val jpeg = ByteArrayOutputStream().apply {
                try { check(bitmap.compress(Bitmap.CompressFormat.JPEG,95,this)) }
                finally { bitmap.recycle() }
            }.toByteArray()
            val pictures = ByteArrayOutputStream()
            val header = if (flac) {
                val old = ByteArrayOutputStream()
                old.write(read(4))
                do {
                    val h = read(4)
                    val length = java.nio.ByteBuffer.wrap(h).int and 0xffffff
                    require(old.size()+4+length <= 8388608)
                    if(old.size()==4) require(length==34 && (h[0].toInt() and 127)==0)
                    val last=h[0].toInt()<0
                    if(old.size()==4) h[0]=0
                    old.write(h)
                    old.write(read(length))
                } while (!last)
                FlacTags.edit(old.toByteArray(),emptyMap(),jpeg,null,pictures,grow=true)
            } else {
                val old = if (id3) {
                    require(head[3].toInt() in 3..4 && head[4].toInt()==0 && head[5].toInt()==0)
                    read(10+TagWriter.size(head,6,true))
                } else {
                    require(head[0].toInt()==-1 && (head[1].toInt() and 0xe0)==0xe0)
                    byteArrayOf(73,68,51,3,0,0,0,0,0,0)
                }
                TagWriter.id3(old,tags,jpeg,null,pictures,grow=true,mime="image/jpeg")
            }
            val dir = folder(c).apply { mkdirs() }
            val file = File(dir, UUID.randomUUID().toString() + if(flac) ".flac" else ".mp3")
            val preview = File(dir,file.name+".jpg")
            try {
                file.outputStream().buffered().use { output ->
                    output.write(header)
                    check(input.copyTo(output,65536)>0)
                }
                preview.writeBytes(jpeg)
                val display = tags["title"]?.filter { it.isLetterOrDigit() || it==' ' }?.trim()?.take(80)
                return FileProvider.getUriForFile(c,c.packageName+".share",file,
                    (display?.takeIf { it.isNotBlank() } ?: "Miusicx")+"."+file.extension)
            } catch(e:Exception) {
                file.delete()
                preview.delete()
                throw e
            }
        }
    }
}
