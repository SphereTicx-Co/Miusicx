package com.sphereticx.miusicx

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.net.Uri
import android.provider.DocumentsContract

internal class LibraryActivityStore private constructor(context: Context) :
    SQLiteOpenHelper(context, "library_activity.db", null, 2) {
    private val favorites = context.getSharedPreferences("playback_favorites", Context.MODE_PRIVATE)

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE tracks (id TEXT PRIMARY KEY, added INTEGER, played INTEGER, plays INTEGER NOT NULL DEFAULT 0)")
        onUpgrade(db, 1, 2)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (oldVersion >= 2) return
        db.execSQL("ALTER TABLE tracks ADD COLUMN uuid TEXT")
        db.execSQL("ALTER TABLE tracks ADD COLUMN listened INTEGER NOT NULL DEFAULT 0")
        db.execSQL("ALTER TABLE tracks ADD COLUMN updated INTEGER")
        db.execSQL("ALTER TABLE tracks ADD COLUMN deleted INTEGER")
        db.execSQL("CREATE UNIQUE INDEX track_uuid ON tracks(uuid)")
        db.execSQL("CREATE TABLE listens (uuid TEXT PRIMARY KEY, track TEXT NOT NULL REFERENCES tracks(uuid), started INTEGER NOT NULL, updated INTEGER NOT NULL, listened INTEGER NOT NULL, deleted INTEGER)")
        db.execSQL("CREATE INDEX listens_track ON listens(track, started)")
        db.rawQuery("SELECT id FROM tracks", null).use {
            while (it.moveToNext()) {
                db.execSQL("UPDATE tracks SET uuid=?, updated=coalesce(played,added,?) WHERE id=?",
                    arrayOf<Any>(java.util.UUID.randomUUID().toString(), System.currentTimeMillis(), it.getString(0)))
            }
        }
    }

    fun scanSnapshot(ids: Set<String>, complete: Boolean, removed: List<String> = emptyList()): Map<String, Any> {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val tracks = readTracks(db, ids)
            val added = System.currentTimeMillis()
            val missing = removed.toMutableList()
            if (complete) {
                db.rawQuery("SELECT id FROM tracks WHERE deleted IS NULL", null).use {
                    while (it.moveToNext()) {
                        val key = it.getString(0)
                        if (key !in ids) missing.add(key)
                    }
                }
            }
            for (key in missing) db.execSQL("UPDATE tracks SET deleted=?, updated=? WHERE id=?", arrayOf<Any>(added, added, key))
            db.compileStatement(
                "INSERT OR IGNORE INTO tracks (id, added, uuid, updated) VALUES (?, ?, ?, ?)",
            ).use { insert ->
                for (id in ids) {
                    val row = tracks[id]
                    if (row?.get(0) != null) {
                        if (row[4] != null) db.execSQL("UPDATE tracks SET deleted=NULL, updated=? WHERE id=?", arrayOf<Any>(added, id))
                        continue
                    }
                    insert.bindString(1, id)
                    insert.bindLong(2, added)
                    insert.bindString(3, java.util.UUID.randomUUID().toString())
                    insert.bindLong(4, added)
                    if (insert.executeInsert() == -1L) {
                        db.execSQL("UPDATE tracks SET added = ?, deleted=NULL WHERE id = ? AND added IS NULL", arrayOf<Any>(added, id))
                    }
                    tracks[id] = listOf(added, row?.get(1), row?.get(2) ?: 0L, row?.get(3) ?: 0L, null)
                }
            }
            db.setTransactionSuccessful()
            return mapOf("tracks" to tracks, "favorites" to favoriteIds().toList())
        } finally {
            db.endTransaction()
        }
    }

    // UTC epoch milliseconds. One listen survives pauses, seeks and queue restoration.
    fun record(uri: Uri, session: String, delta: Long) {
        val db = writableDatabase
        val id = key(uri)
        val now = System.currentTimeMillis()
        db.beginTransaction()
        try {
            db.execSQL("INSERT OR IGNORE INTO tracks(id,uuid,updated) VALUES (?,?,?)",
                arrayOf<Any>(id, java.util.UUID.randomUUID().toString(), now))
            db.execSQL("INSERT OR IGNORE INTO listens(uuid,track,started,updated,listened) SELECT ?,uuid,?,?,0 FROM tracks WHERE id=?",
                arrayOf<Any>(session,now,now,id))
            db.execSQL("UPDATE tracks SET plays=plays+changes(), played=?, updated=?, listened=listened+? WHERE id=?",
                arrayOf<Any>(now,now,delta,id))
            db.execSQL("UPDATE listens SET updated=?, listened=listened+? WHERE uuid=?", arrayOf<Any>(now,delta,session))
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
        val args = if (ids.size <= 500) ids.toTypedArray() else null
        val filter = if (args == null) "" else " WHERE id IN (${args.joinToString { "?" }})"
        db.rawQuery("SELECT id, added, played, plays, listened, deleted FROM tracks$filter", args).use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0)
                if (id in ids) tracks[id] = listOf(
                    if (cursor.isNull(1)) null else cursor.getLong(1),
                    if (cursor.isNull(2)) null else cursor.getLong(2),
                    cursor.getLong(3), cursor.getLong(4), if (cursor.isNull(5)) null else cursor.getLong(5),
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
