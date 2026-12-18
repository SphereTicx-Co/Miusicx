package com.sphereticx.miusicx

import android.content.Context
import android.net.Uri
import android.system.Os
import java.io.*

/** Only replaces the existing tag region. Audio offsets never change. */
internal object TagWriter {
    fun write(c:Context,uri:Uri,key:String,values:Map<String,String>,image:ByteArray?,restore:Boolean){
        requireNotNull(c.contentResolver.openFileDescriptor(uri,"rw")).use { p ->
            val fd=p.fileDescriptor
            fun read(n:Int,start:Int=0):ByteArray{
                val data=ByteArray(n)
                var pos=0
                while(pos<n){
                    val count=Os.pread(fd,data,pos,n-pos,start.toLong()+pos)
                    require(count>0){"Lectura incompleta"}
                    pos+=count
                }
                return data
            }
            val h=read(10)
            val v=h[3].toInt()
            val flac=String(h,0,4)=="fLaC"
            require(flac || String(h,0,3)=="ID3" && v in 3..4 && h[4].toInt()==0 && h[5].toInt()==0){"Cabecera ID3 no compatible. Guarda solo en Miusicx."}
            val total=if(flac) FlacTags.length{start,length->read(length,start)} else 10+size(h,6,true)
            require(p.statSize>total)
            val old=read(total)
            val pictures=ByteArrayOutputStream()
            val apic=File(c.filesDir,"$key.apic")
            val next=if(flac){
                FlacTags.edit(old,values,image,if(restore)apic.readBytes() else null,pictures)
            }else{
                id3(old,values,image,if(restore)apic.readBytes() else null,pictures)
            }
            val backup=File(c.filesDir,"$key.id3-backup")
            fun persist(file:File,data:ByteArray){
                val tmp=File(file.path+".tmp")
                tmp.outputStream().use{it.write(data);it.fd.sync()}
                check(tmp.readBytes().contentEquals(data) && tmp.renameTo(file))
            }
            require(!backup.exists()){"Hay una copia de recuperación pendiente. No se ha escrito."}
            if(image!=null && !apic.exists())persist(apic,pictures.toByteArray())
            check(read(total).contentEquals(old))
            persist(backup,old)
            fun replace(data:ByteArray){
                var offset=if(flac)42 else 10
                while(offset<total){
                    val count=Os.pwrite(fd,data,offset,total-offset,offset.toLong())
                    check(count>0)
                    offset+=count
                }
                Os.fsync(fd)
                check(read(total).contentEquals(data))
            }
            try{
                replace(next)
            }catch(e:Exception){
                replace(old)
                backup.delete()
                throw e
            }
            backup.delete()
            if(restore)apic.delete()
        }
    }

    fun size(data:ByteArray,at:Int,sync:Boolean):Int{
        var n=0L
        for(i in at..at+3){
            val b=data[i].toInt() and 255
            require(!sync || b<128)
            n=n*(if(sync)128 else 256)+b
        }
        require(n in 1..8388608L){"Etiqueta demasiado grande o dañada"}
        return n.toInt()
    }

    fun id3(old:ByteArray,values:Map<String,String>,image:ByteArray?,original:ByteArray?,
            pictures:ByteArrayOutputStream,grow:Boolean=false,mime:String="image/webp"):ByteArray {
        val total=old.size
        val h=old.copyOf(10)
        val v=h[3].toInt()
        val fields=mapOf("title" to "TIT2","artist" to "TPE1","album" to "TALB","albumArtist" to "TPE2","year" to (if(v==3)"TYER" else "TDRC"),"trackNumber" to "TRCK","discNumber" to "TPOS","genre" to "TCON","composer" to "TCOM","isrc" to "TSRC")
        val changes=values.mapKeys{fields.getValue(it.key)}
        val out=ByteArrayOutputStream()
        out.write(h)
        var pos=10
        while(pos+10<=total && old[pos].toInt()!=0){
            val name=String(old,pos,4)
            require(name.matches(Regex("[A-Z0-9]{4}")) && old[pos+8].toInt()==0 && old[pos+9].toInt()==0){"Marcos ID3 protegidos o no compatibles"}
            val length=size(old,pos+4,v==4)+10
            require(pos+length<=total)
            if(name=="APIC" && (image!=null || original!=null))pictures.write(old,pos,length)
            else if(name !in changes)out.write(old,pos,length)
            pos+=length
        }
        require((pos until total).all{old[it].toInt()==0}){"Relleno ID3 no compatible"}
        fun frame(name:String,bytes:ByteArray){
            out.write(name.toByteArray())
            val bits=if(v==4)7 else 8
            for(i in 3 downTo 0)out.write((bytes.size shr (bits*i)) and ((1 shl bits)-1))
            out.write(byteArrayOf(0,0))
            out.write(bytes)
        }
        changes.forEach{(name,value)->if(value.isNotEmpty())frame(name,byteArrayOf(1)+value.toByteArray(Charsets.UTF_16))}
        if(image!=null)frame("APIC",byteArrayOf(0)+mime.toByteArray()+byteArrayOf(0,3,0)+image)
        if(original!=null)out.write(original)
        if(grow){
            val bytes=out.toByteArray()
            for(i in 0..3)bytes[9-i]=(((bytes.size-10) ushr (7*i)) and 127).toByte()
            return bytes
        }
        require(out.size()<=total){"No hay espacio en la etiqueta ID3 sin mover el audio. Guarda solo en Miusicx."}
        return out.toByteArray().copyOf(total)
    }
}
