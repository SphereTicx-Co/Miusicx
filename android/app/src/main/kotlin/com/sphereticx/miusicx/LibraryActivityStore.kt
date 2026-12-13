package com.sphereticx.miusicx

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.net.Uri
import android.provider.DocumentsContract

internal class LibraryActivityStore private constructor(context: Context) :
    SQLiteOpenHelper(context, "library_activity.db", null, 1) {
    private val favorites = context.getSharedPreferences("playback_favorites", Context.MODE_PRIVATE)

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE tracks (id TEXT PRIMARY KEY, added INTEGER, played INTEGER, plays INTEGER NOT NULL DEFAULT 0)")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit

    fun scanSnapshot(ids: Set<String>): Map<String, Any> {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val tracks = readTracks(db, ids)
            val added = System.currentTimeMillis()
            db.compileStatement(
                "INSERT OR IGNORE INTO tracks (id, added) VALUES (?, ?)",
            ).use { insert ->
                for (id in ids) {
                    val row = tracks[id]
                    if (row?.get(0) != null) continue
                    insert.bindString(1, id)
                    insert.bindLong(2, added)
                    if (insert.executeInsert() == -1L) {
                        db.execSQL("UPDATE tracks SET added = ? WHERE id = ? AND added IS NULL", arrayOf<Any>(added, id))
                    }
                    tracks[id] = listOf(added, row?.get(1), row?.get(2) ?: 0L)
                }
            }
            db.setTransactionSuccessful()
            return mapOf("tracks" to tracks, "favorites" to favoriteIds().toList())
        } finally {
            db.endTransaction()
        }
    }

    fun record(uri: Uri) {
        val db = writableDatabase
        val id = key(uri)
        db.beginTransaction()
        try {
            db.execSQL("INSERT OR IGNORE INTO tracks (id) VALUES (?)", arrayOf(id))
            db.execSQL(
                "UPDATE tracks SET plays = plays + 1, played = ? WHERE id = ?",
                arrayOf<Any>(System.currentTimeMillis(), id),
            )
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun favoriteIds(): Set<String> = favorites.getStringSet("tracks", emptySet()).orEmpty()

    fun isFavorite(uri: Uri): Boolean = key(uri) in favoriteIds()

    fun setFavorite(uri: Uri, enabled: Boolean) {
        setFavorites(setOf(key(uri)), enabled)
    }

    fun setFavorites(changes: Set<String>, enabled: Boolean) {
        val ids = favoriteIds()
        favorites.edit().putStringSet("tracks", if (enabled) ids + changes else ids - changes).apply()
    }

    fun snapshot(ids: Set<String>): Map<String, Any> =
        mapOf("tracks" to readTracks(readableDatabase, ids), "favorites" to favoriteIds().toList())

    private fun readTracks(db: SQLiteDatabase, ids: Set<String>): MutableMap<String, List<Long?>> {
        val tracks = HashMap<String, List<Long?>>()
        if (ids.isEmpty()) return tracks
        db.rawQuery("SELECT id, added, played, plays FROM tracks", null).use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0)
                if (id in ids) tracks[id] = listOf(
                    if (cursor.isNull(1)) null else cursor.getLong(1),
                    if (cursor.isNull(2)) null else cursor.getLong(2),
                    cursor.getLong(3),
                )
            }
        }
        return tracks
    }

    private fun key(uri: Uri): String =
        DocumentsContract.buildDocumentUri(requireNotNull(uri.authority), DocumentsContract.getDocumentId(uri)).toString()

    companion object {
        private var instance: LibraryActivityStore? = null

        @Synchronized fun of(context: Context): LibraryActivityStore =
            instance ?: LibraryActivityStore(context.applicationContext).also { instance = it }
    }
}
