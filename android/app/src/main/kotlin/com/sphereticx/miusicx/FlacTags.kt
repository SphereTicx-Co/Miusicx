package com.sphereticx.miusicx

import android.graphics.BitmapFactory
import java.io.*
import java.nio.ByteBuffer
import java.nio.ByteOrder

internal object FlacTags {
    private val names=mapOf("title" to "TITLE","artist" to "ARTIST","album" to "ALBUM","albumArtist" to "ALBUMARTIST",
        "year" to "DATE","trackNumber" to "TRACKNUMBER","discNumber" to "DISCNUMBER","genre" to "GENRE","composer" to "COMPOSER","isrc" to "ISRC")

    fun length(read:(Int,Int)->ByteArray):Int {
        var pos=4
        repeat(512){
            val header=ByteBuffer.wrap(read(pos,4)).int
            val length=header and 0xffffff
            if(pos==4)require(length==34 && header ushr 24==0){"FLAC sin bloque STREAMINFO compatible"}
            pos+=4+length
            require(pos<=8388608){"Metadatos FLAC demasiado grandes"}
            if(header<0)return pos
        }
        error("FLAC")
    }

    private fun comments(original:ByteArray,values:Map<String,String>):ByteArray {
        val input=ByteBuffer.wrap(original).order(ByteOrder.LITTLE_ENDIAN)
        fun field():ByteArray{
            val n=input.int
            require(n in 0..input.remaining())
            return ByteArray(n).also{input.get(it)}
        }
        val vendor=field()
        val updates=values.mapKeys{names.getValue(it.key)}
        val kept=mutableListOf<ByteArray>()
        val count=input.int
        require(count in 0..20000)
        repeat(count){
            val bytes=field()
            val key=String(bytes).substringBefore('=').uppercase()
            if(key !in updates)kept.add(bytes)
        }
        require(!input.hasRemaining())
        for((key,value) in updates)if(value.isNotEmpty())kept.add("$key=$value".toByteArray())
        val output=ByteArrayOutputStream()
        val writer=DataOutputStream(output)
        fun put(data:ByteArray){
            writer.writeInt(Integer.reverseBytes(data.size))
            writer.write(data)
        }
        put(vendor)
        writer.writeInt(Integer.reverseBytes(kept.size))
        kept.forEach(::put)
        return output.toByteArray()
    }

    fun edit(old:ByteArray,values:Map<String,String>,image:ByteArray?,original:ByteArray?,pictures:ByteArrayOutputStream,grow:Boolean=false):ByteArray{
        val input=ByteBuffer.wrap(old)
        input.position(42)
        val output=ByteArrayOutputStream()
        output.write(old,0,42)
        val writer=DataOutputStream(output)
        var commented=false
        while(input.hasRemaining()){
            val header=input.int
            val type=(header ushr 24) and 127
            require(type in 1..6)
            val bytes=ByteArray(header and 0xffffff)
            input.get(bytes)
            when{
                type==1 -> require(bytes.all{it.toInt()==0})
                type==4 -> {
                    require(!commented)
                    commented=true
                    val changed=if(values.isEmpty())bytes else comments(bytes,values)
                    writer.writeInt((4 shl 24) or changed.size)
                    writer.write(changed)
                }
                type==6 && (image!=null || original!=null) -> {
                    DataOutputStream(pictures).writeInt(header and Int.MAX_VALUE)
                    pictures.write(bytes)
                }
                else -> {
                    writer.writeInt(header and Int.MAX_VALUE)
                    writer.write(bytes)
                }
            }
        }
        require(commented || values.isEmpty()){"FLAC sin comentarios Vorbis. Guarda solo en Miusicx."}
        if(original!=null)writer.write(original)
        if(image!=null){
            val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true}
            BitmapFactory.decodeByteArray(image,0,image.size,bounds)
            val mime=(if(grow)"image/jpeg" else "image/webp").toByteArray()
            writer.writeInt((6 shl 24) or (32+mime.size+image.size))
            writer.writeInt(3)
            writer.writeInt(mime.size)
            writer.write(mime)
            writer.writeInt(0)
            writer.writeInt(bounds.outWidth)
            writer.writeInt(bounds.outHeight)
            writer.writeInt(24)
            writer.writeInt(0)
            writer.writeInt(image.size)
            writer.write(image)
        }
        if(grow){
            writer.writeInt(0x81000000.toInt())
            return output.toByteArray()
        }
        val padding=old.size-output.size()-4
        require(padding>=0){"FLAC sin espacio suficiente. Guarda solo en Miusicx."}
        writer.writeInt(0x81000000.toInt() or padding)
        return output.toByteArray().copyOf(old.size)
    }
}