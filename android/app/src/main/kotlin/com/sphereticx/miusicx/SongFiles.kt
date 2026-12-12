package com.sphereticx.miusicx

import android.app.Activity
import android.content.*
import android.graphics.*
import android.media.MediaMetadataRetriever as R
import android.media.MediaExtractor
import android.net.Uri
import android.provider.DocumentsContract as DC
import io.flutter.plugin.common.*
import java.io.*
import java.security.MessageDigest
import java.util.concurrent.Executors
import org.json.JSONObject

internal class SongFiles(private val app:Activity,messenger:BinaryMessenger){
    private val channel=MethodChannel(messenger,"com.sphereticx.miusicx/song")
    private val worker=Executors.newSingleThreadExecutor()
    private var pending:Pair<MethodCall,MethodChannel.Result>?=null
    private val resolver=app.contentResolver
    init {
        worker.execute { SongShare.clean(app) }
        channel.setMethodCallHandler { call,out ->
            if (call.method == "online") {
                out.success(runCatching {
                    val networks = app.getSystemService(android.net.ConnectivityManager::class.java)
                    networks?.getNetworkCapabilities(networks.activeNetwork)
                        ?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
                }.getOrNull())
                return@setMethodCallHandler
            }
            val uri=Uri.parse(call.argument<String>("uri")!!)
            try {
                when(call.method){
                    "pick","write" -> {
                        check(pending==null)
                        val write=call.method=="write"
                        val intent=Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                            .setType(if(write)"audio/*" else "image/*")
                        if(write)intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                        app.startActivityForResult(intent,8612)
                        pending=call to out
                    }
                    "folder" -> {
                        val parent=requireNotNull(parent(uri))
                        val view=Intent(Intent.ACTION_VIEW).setDataAndType(parent,DC.Document.MIME_TYPE_DIR)
                        try{
                            app.startActivity(view)
                        }catch(e:ActivityNotFoundException){
                            if(android.os.Build.VERSION.SDK_INT<26)throw e
                            app.startActivity(Intent(Intent.ACTION_OPEN_DOCUMENT).setType("audio/*")
                                .putExtra(DC.EXTRA_INITIAL_URI,parent))
                        }
                        out.success(true)
                    }
                    "open" -> {
                        val intent=Intent(Intent.ACTION_VIEW).setDataAndType(uri,resolver.getType(uri)?:"audio/*")
                        app.startActivity(intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                        out.success(true)
                    }
                    else -> run(call,out,null)
                }
            }catch(e:Exception){out.error("action","Acción no disponible en este dispositivo",null)}
        }
    }
    fun result(code:Int,selected:Uri?){
        if(code!=8612)return
        val (call,out)=pending?:return
        pending=null
        if(selected==null)out.success(null) else run(call,out,selected)
    }
    private fun run(call:MethodCall,out:MethodChannel.Result,selected:Uri?) {
        worker.execute {
            try{
                val uri=Uri.parse(call.argument<String>("uri")!!)
                val key=id(uri)
                val prefs=prefs(app)
                val result:Any=when(call.method){
                    "share" -> {
                        val intent = SongShare.prepare(app,uri,call)
                        app.runOnUiThread {
                            try {
                                check(!app.isFinishing && !app.isDestroyed)
                                app.startActivity(Intent.createChooser(intent,"Compartir archivo"))
                                out.success(true)
                            } catch (_: Exception) { out.error("share","No se pudo abrir el menú para compartir",null) }
                        }
                        return@execute
                    }
                    "info" -> info(uri)
                    "pick" -> resolver.openInputStream(selected!!)!!.use { optimize(limited(it)) }
                    "cover" -> {
                        val data=call.argument<ByteArray>("bytes")?.let(::optimize)
                        val targets=call.argument<Map<String,String>>("targets")!!
                        val edit=prefs.edit()
                        val previous=mutableListOf<File>()
                        val folder=File(app.filesDir,"caratulas").apply{mkdirs()}
                        val filename=call.argument<String>("title").orEmpty().filter{it.isLetterOrDigit() || it==' '}.take(32).ifBlank{"Canción"}
                        val file=File(folder,"$filename-$key-${System.nanoTime()}.webp")
                        if(data!=null) file.outputStream().use{it.write(data);it.fd.sync()}
                        for(source in targets.keys){
                            val field="art"+id(Uri.parse(source))
                            prefs.getString(field,null)?.let{previous.add(File(folder,it))}
                            edit.putString(field,if(data==null)null else file.name)
                        }
                        check(edit.commit())
                        val remaining=prefs.all.values.toSet()
                        previous.distinct().filterNot{it.name in remaining}.forEach{it.delete()}
                        true
                    }
                    "save","write" -> {
                        val values=call.argument<Map<String,String>>("values").orEmpty()
                        val obj=JSONObject(prefs.getString(key,"{}")!!)
                        values.forEach{(k,v)->obj.put(k,v)}
                        if(selected!=null){
                            require(selected.authority==uri.authority && DC.getDocumentId(selected)==DC.getDocumentId(uri)){"Selecciona exactamente la canción original."}
                            val embed=call.argument<Boolean>("embed")==true
                            val restore=call.argument<Boolean>("restore")==true
                            TagWriter.write(app,selected,key,values,if(embed)optimize(requireNotNull(call.argument<ByteArray>("bytes"))) else null,restore)
                        }
                        check(prefs.edit().putString(key,obj.toString()).commit())
                        true
                    }
                    else -> error("Operación desconocida")
                }
                out.success(result)
            }catch(e:Exception){
                out.error("file",if(e is IllegalArgumentException)e.message else "No se pudo completar la operación. Comprueba el acceso y el espacio disponible.",null)
            }
        }
    }
    private fun parent(uri:Uri):Uri? {
        if(uri.authority!="com.android.externalstorage.documents")return null
        val doc=DC.getDocumentId(uri)
        val folder=doc.substringBeforeLast('/',"")
        val root=DC.getTreeDocumentId(uri)
        if(folder.isEmpty() || !(folder==root || folder.startsWith("$root/")))return null
        return DC.buildDocumentUri(requireNotNull(uri.authority),folder)
    }
    private fun info(uri:Uri):Map<String,Any?>{
        val m=mutableMapOf<String,Any?>("uri" to uri.toString(),"path" to DC.getDocumentId(uri),"mime" to resolver.getType(uri))
        resolver.query(uri,arrayOf("_display_name","_size"),null,null,null)?.use{
            if(it.moveToFirst()){m["name"]=it.getString(0);m["size"]=it.getString(1)}
        }
        val r=R()
        try{
            r.setDataSource(app,uri)
            mapOf("title" to R.METADATA_KEY_TITLE,"artist" to R.METADATA_KEY_ARTIST,"album" to R.METADATA_KEY_ALBUM,
                "albumArtist" to R.METADATA_KEY_ALBUMARTIST,"year" to R.METADATA_KEY_YEAR,"genre" to R.METADATA_KEY_GENRE,
                "trackNumber" to R.METADATA_KEY_CD_TRACK_NUMBER,"discNumber" to R.METADATA_KEY_DISC_NUMBER,
                "composer" to R.METADATA_KEY_COMPOSER,"bitrate" to R.METADATA_KEY_BITRATE,"duration" to R.METADATA_KEY_DURATION
            ).forEach{(k,v)->m[k]=r.extractMetadata(v)}
        }finally{r.release()}
        val ex=MediaExtractor()
        try{
            runCatching{
                ex.setDataSource(app,uri,null)
                val format=(0 until ex.trackCount).map{ex.getTrackFormat(it)}.first{it.getString("mime")?.startsWith("audio/")==true}
                for(k in listOf("sample-rate","channel-count","bits-per-sample"))if(format.containsKey(k))m[k]=format.getInteger(k)
                m["codec"]=format.getString("mime")
            }
        }finally{ex.release()}
        m["folder"]=parent(uri)!=null
        m["embeddedBackup"]=File(app.filesDir,id(uri)+".apic").exists()
        return tags(app,uri,m)
    }
    private fun limited(input:InputStream):ByteArray{
        val bytes=ByteArrayOutputStream()
        val buf=ByteArray(16384)
        while(true){
            val n=input.read(buf)
            if(n<0)break
            require(bytes.size()+n<=16000000){"Imagen superior a 16 MB"}
            bytes.write(buf,0,n)
        }
        return bytes.toByteArray()
    }
    @Suppress("DEPRECATION")
    private fun optimize(data:ByteArray):ByteArray{
        val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true}
        BitmapFactory.decodeByteArray(data,0,data.size,bounds)
        require(bounds.outWidth in 1..24000 && bounds.outHeight in 1..24000){"Imagen no compatible"}
        bounds.inJustDecodeBounds=false
        while(maxOf(bounds.outWidth,bounds.outHeight)/bounds.inSampleSize.coerceAtLeast(1)>1200)
            bounds.inSampleSize=bounds.inSampleSize.coerceAtLeast(1)*2
        val img=requireNotNull(BitmapFactory.decodeByteArray(data,0,data.size,bounds))
        val scale=minOf(1.0,600.0/maxOf(img.width,img.height))
        val small=Bitmap.createScaledBitmap(img,(img.width*scale).toInt().coerceAtLeast(1),(img.height*scale).toInt().coerceAtLeast(1),true)
        val bytes=ByteArrayOutputStream()
        check(small.compress(Bitmap.CompressFormat.WEBP,90,bytes))
        small.recycle()
        if(small!==img)img.recycle()
        return bytes.toByteArray()
    }
    fun close(){channel.setMethodCallHandler(null);worker.shutdown()}
    companion object{
        private fun prefs(c:Context)=c.getSharedPreferences("song_edits",0)
        private fun id(uri:Uri):String{
            val raw=(uri.authority+"|"+DC.getDocumentId(uri)).toByteArray()
            val hash=MessageDigest.getInstance("SHA-256").digest(raw)
            return android.util.Base64.encodeToString(hash,11)
        }
        fun artVersion(c:Context,uri:Uri)=prefs(c).getString("art"+id(uri),null)
        fun cover(c:Context,uri:Uri):ByteArray?{
            val name=artVersion(c,uri)?:return null
            return runCatching{File(c.filesDir,"caratulas/$name").readBytes()}.getOrNull()
        }
        fun tags(c:Context,uri:Uri,base:Map<String,Any?>):Map<String,Any?>{
            val json=prefs(c).getString(id(uri),null)?:return base
            val obj=JSONObject(json)
            return base+obj.keys().asSequence().associateWith { k ->
                val v=obj.getString(k)
                if(k in listOf("year","discNumber","trackNumber")) v.substringBefore('/').toIntOrNull() else v.ifBlank{null}
            }
        }
        fun updated(c:Context,t:PlaybackTrack):PlaybackTrack{
            val m=tags(c,t.uri,mapOf("title" to t.title,"artist" to t.artist,"album" to t.album,"year" to t.year))
            return t.copy(title=m["title"] as? String,artist=m["artist"] as? String,album=m["album"] as? String,year=m["year"] as? Int)
        }
    }
}