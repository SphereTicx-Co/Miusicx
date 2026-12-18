package com.sphereticx.miusicx

import java.io.*
import java.nio.ByteBuffer
import java.nio.charset.Charset

internal object LyricTags {
    private const val MAX = 1024 * 1024
    fun decode(b: ByteArray): String {
        require(b.size <= MAX)
        val prefix = b.take(2).map { it.toInt() and 255 }
        val text = when (prefix) {
            listOf(255,254), listOf(254,255) -> String(b, Charsets.UTF_16)
            else -> runCatching { Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(b)).toString() }
                .getOrElse { String(b, Charset.forName("windows-1252")) }
        }
        return text.trim('\uFEFF','\u0000')
    }

    private fun DataInputStream.bytes(n: Int): ByteArray {
        require(n in 0..MAX)
        return ByteArray(n).also { readFully(it) }
    }

    private fun DataInputStream.skipExact(n: Long) {
        require(n >= 0)
        var left = n
        while (left > 0) {
            val moved = skip(left)
            if (moved == 0L) throw EOFException()
            left -= moved
        }
    }

    fun read(stream: InputStream, identifiers: MutableMap<String,String>? = null): List<String> {
        val input = DataInputStream(stream.buffered())
        val found = mutableListOf<String>()
        var total = 0
        fun add(text: String) {
            total += text.length
            require(total <= MAX && found.size < 16)
            if (text.isNotBlank() && text !in found) found.add(text)
        }
        runCatching {
            input.mark(12)
            val magic = String(input.bytes(8), Charsets.ISO_8859_1)
            input.reset()
            when {
                magic.startsWith("ID3") -> id3(input, identifiers, ::add)
                magic.startsWith("fLaC") -> {
                    input.readInt()
                    for (i in 0..511) {
                        val header = input.readInt()
                        val size = header and 0xffffff
                        if (header ushr 24 and 127 == 4) comments(input, identifiers, ::add)
                        else input.skipExact(size.toLong())
                        if (header < 0 || header ushr 24 and 127 == 4) break
                    }
                }
                magic.startsWith("OggS") -> {
                    val packet = ByteArrayOutputStream()
                    for (page in 0..127) {
                        require(input.readInt() == 0x4f676753)
                        input.skipExact(22)
                        val segments = input.bytes(input.readUnsignedByte())
                        for (part in segments) {
                            val n = part.toInt() and 255
                            require(packet.size() + n <= MAX * 8)
                            packet.write(input.bytes(n))
                            if (n == 255) continue
                            val b = packet.toByteArray()
                            val head = String(b.take(8).toByteArray(), Charsets.ISO_8859_1)
                            if (head == "OpusTags" || head.startsWith("\u0003vorbis")) {
                                val data = DataInputStream(b.inputStream())
                                data.skipExact(if (head == "OpusTags") 8L else 7L)
                                comments(data, identifiers, ::add)
                                return found
                            }
                            packet.reset()
                        }
                    }
                }
                magic.endsWith("ftyp") -> atoms(input, Long.MAX_VALUE, 0, ::add)
            }
        }
        return found
    }

    private fun comments(input: DataInputStream, identifiers: MutableMap<String,String>?, add: (String) -> Unit) {
        fun length() = Integer.reverseBytes(input.readInt()).also { require(it in 0..8388608) }
        input.skipExact(length().toLong())
        repeat(length().also { require(it <= 20000) }) {
            val size = length()
            if (size > MAX) input.skipExact(size.toLong()) else {
                val field = String(input.bytes(size), Charsets.UTF_8)
                when (field.substringBefore('=').uppercase()) {
                    "ISRC" -> identifiers?.put("isrc",field.substringAfter('=').take(12))
                    "MUSICBRAINZ_TRACKID" -> identifiers?.put("mbid",field.substringAfter('=').take(36))
                    "LYRICS","UNSYNCEDLYRICS","SYNCEDLYRICS","UNSYNCED LYRICS","LYRIC" ->
                        add(field.substringAfter('=', ""))
                }
            }
        }
    }

    private fun atoms(input: DataInputStream, length: Long, depth: Int, add: (String) -> Unit) {
        var left = length
        val path = listOf("moov","udta","meta","ilst","©lyr","data")
        repeat(4096) {
            if (left < 8) return
            val size = input.readInt().toLong() and 0xffffffffL
            val name = String(input.bytes(4), Charsets.ISO_8859_1)
            val full = if (size == 1L) input.readLong() else size
            require(full in 8..left)
            left -= full
            val payload = full - if (size == 1L) 16 else 8
            if (name != path[depth]) input.skipExact(payload)
            else if (name == "data") {
                require(payload in 8..MAX.toLong())
                val kind = input.readInt()
                input.readInt()
                val data = input.bytes(payload.toInt()-8)
                add(if (kind == 2) String(data, Charsets.UTF_16BE) else decode(data))
            } else {
                val skip = if (name == "meta") 4L else 0L
                input.skipExact(skip)
                atoms(input, payload-skip, depth+1, add)
                if (name == "moov") return
            }
        }
        error("atoms")
    }

    private fun id3(input: DataInputStream, identifiers: MutableMap<String,String>?, add: (String) -> Unit) {
        fun sync(n: Int) = (n and 127) or ((n shr 8 and 127) shl 7) or
            ((n shr 16 and 127) shl 14) or ((n shr 24 and 127) shl 21)
        input.skipExact(3)
        val version = input.readUnsignedByte()
        require(version in 3..4)
        input.readByte()
        val flags = input.readUnsignedByte()
        var left = sync(input.readInt())
        if (flags and 64 != 0) {
            val n = input.readInt()
            val size = if (version == 4) sync(n)-4 else n
            input.skipExact(size.toLong())
            left -= size + 4
        }
        repeat(4096) {
            if (left < 10) return
            val name = String(input.bytes(4))
            val raw = input.readInt()
            val size = if (version == 4) sync(raw) else raw
            input.readShort()
            require(size in 1..left-10)
            left -= size+10
            if (identifiers != null && name == "TSRC" && size in 2..128) {
                val data=input.bytes(size)
                val charset=listOf(Charsets.ISO_8859_1,Charsets.UTF_16,Charsets.UTF_16BE,Charsets.UTF_8).getOrNull(data[0].toInt())
                if(charset!=null) identifiers["isrc"]=String(data,1,size-1,charset).trimEnd(0.toChar())
            } else if (identifiers != null && name == "UFID" && size <= 256) {
                val value=String(input.bytes(size),Charsets.ISO_8859_1)
                if(value.substringBefore(0.toChar())=="http://musicbrainz.org") identifiers["mbid"]=value.substringAfter(0.toChar(),"")
            } else if (name != "USLT" && name != "SYLT") input.skipExact(size.toLong()) else {
                val b = input.bytes(size)
                val enc = listOf(Charsets.ISO_8859_1,Charsets.UTF_16,Charsets.UTF_16BE,Charsets.UTF_8)[b[0].toInt()]
                val step = if (b[0].toInt() in 1..2) 2 else 1
                var i = if (name == "USLT") 4 else 6
                fun field(): String {
                    val start = i
                    while (i+step <= b.size && (b[i].toInt()!=0 || step==2 && b[i+1].toInt()!=0)) i+=step
                    val text = String(b,start,i-start,enc)
                    i+=step
                    return text
                }
                field()
                if (name == "USLT") add(field())
                else if (b[4].toInt()==2) add(buildString {
                    while (i < b.size) {
                        val line = field()
                        val ms = ByteBuffer.wrap(b,i,4).int
                        i+=4
                        require(ms>=0)
                        appendLine(java.lang.String.format(java.util.Locale.ROOT,"[%02d:%02d.%03d]%s",ms/60000,ms/1000%60,ms%1000,line.trim()))
                        require(length<=MAX)
                    }
                })
            }
        }
    }
}
