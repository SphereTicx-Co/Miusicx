package com.sphereticx.miusicx
import java.nio.ByteBuffer

fun main() {
    val song = "[00:02.50]Árbol 音"
    fun int(n:Int)=ByteBuffer.allocate(4).putInt(n).array()
    fun le(n:Int)=int(n).reversedArray()
    fun checkTag(data:ByteArray,expected:String=song) {
        check(LyricTags.read(data.inputStream())==listOf(expected))
        check(LyricTags.read(data.copyOf(10).inputStream()).isEmpty())
    }
    val field="LYRICS=$song".toByteArray()
    val comments=le(0)+le(1)+le(field.size)+field
    checkTag("fLaC".toByteArray()+int(34)+ByteArray(34)+int(0x84000000.toInt()+comments.size)+comments)
    for (name in listOf("OpusTags","\u0003vorbis")) {
        val packet=name.toByteArray()+comments
        checkTag("OggS".toByteArray()+ByteArray(22)+byteArrayOf(1,packet.size.toByte())+packet)
    }
    fun atom(name:String,data:ByteArray)=int(data.size+8)+name.toByteArray(Charsets.ISO_8859_1)+data
    var atom=atom("data",int(1)+int(0)+song.toByteArray())
    for(name in listOf("©lyr","ilst","meta","udta","moov")) atom=atom(name,if(name=="meta")int(0)+atom else atom)
    checkTag(atom("ftyp",int(0))+atom)
    fun mp3(name:String,payload:ByteArray):ByteArray {
        val frame=name.toByteArray()+int(payload.size)+ByteArray(2)+payload
        return "ID3".toByteArray()+byteArrayOf(3,0,0)+int(frame.size)+frame
    }
    val ids=mutableMapOf<String,String>()
    LyricTags.read(mp3("TSRC",byteArrayOf(3)+"USABC1234567".toByteArray()).inputStream(),ids)
    check(ids["isrc"]=="USABC1234567")
    val mbid="12345678-abcd-abcd-abcd-123456789abc"
    LyricTags.read(mp3("UFID","http://musicbrainz.org".toByteArray()+byteArrayOf(0)+mbid.toByteArray()).inputStream(),ids)
    check(ids["mbid"]==mbid)
    checkTag(mp3("USLT",byteArrayOf(3,101,110,103,0)+song.toByteArray()))
    checkTag(mp3("SYLT",byteArrayOf(3,101,110,103,2,1,0,65,0)+int(1200)),"[00:01.200]A\n")
    check(LyricTags.decode(song.toByteArray(Charsets.UTF_16))==song)
    check(LyricTags.decode(byteArrayOf(-15))=="ñ")
    val t=SleepTimer()
    for(fade in listOf(5,10,30)){
        t.set(50,1,0,fade)
        check(t.remaining(50)==60000L && t.gain(60050L-500*fade,0,0)==.5f)
        check(t.gain(60050,0,0)==0f)
        t.set(60050)
        check(t.gain(60050,0,0)==1f)
    }
    t.set(0,0,2,10)
    check(t.gain(0,5000,10000)==1f && !t.complete())
    check(t.gain(0,5000,10000)==.5f && t.complete() && !t.complete())
    check(t.gain(0,10000,10000)==1f)
    for (shuffle in listOf(false,true)) {
        for (mode in listOf(RepeatMode.ONE,RepeatMode.ALL)) {
            val order = PlaybackOrder()
            order.reset(4,0,shuffle)
            order.repeat = mode
            t.set(0,0,3,0)
            var index = order.next(0,false) ?: 0
            check(t.songs==3)
            repeat(2) {
                check(!t.complete())
                val next = checkNotNull(order.next(index,true))
                if(mode==RepeatMode.ONE) check(next==index)
                index = next
            }
            check(t.complete())
            t.set(0,0,2)
            t.set(0)
            check(!t.complete())
        }
    }
    println("OK MP3 FLAC OGG Opus M4A Unicode timer fade")
}
