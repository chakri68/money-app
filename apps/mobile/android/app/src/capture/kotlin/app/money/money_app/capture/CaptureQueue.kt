package app.money.money_app.capture

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import org.json.JSONObject

/**
 * Durable, encrypted inbox for raw capture events. Written by the SMS receiver
 * without any Flutter engine; drained by Dart. Rows are never deleted by
 * processing, only marked, so replay is safe and duplicates are rejected by
 * the UNIQUE hash.
 *
 * Spike storage: plain SQLite file with per-row AES-GCM payloads. Metadata
 * (timestamps, status) is not encrypted. Replace with SQLCipher if the
 * P0 storage spike adopts it for the native side too.
 */
class CaptureQueue private constructor(context: Context) :
    SQLiteOpenHelper(context, "capture_queue.db", null, 3) {

    init {
        KeystoreCrypto.init(context)
    }

    companion object {
        @Volatile private var instance: CaptureQueue? = null
        fun get(context: Context): CaptureQueue =
            instance ?: synchronized(this) {
                instance ?: CaptureQueue(context.applicationContext).also { instance = it }
            }
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE events (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              hash TEXT NOT NULL UNIQUE,
              source TEXT NOT NULL,
              received_at INTEGER NOT NULL,
              iv BLOB NOT NULL,
              payload BLOB NOT NULL,
              status TEXT NOT NULL DEFAULT 'pending',
              result_iv BLOB,
              result BLOB,
              created_at INTEGER NOT NULL
            )
            """.trimIndent(),
        )
        db.execSQL("CREATE INDEX events_status ON events(status, received_at)")
        createRules(db)
        createAiStore(db)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (oldVersion < 2) createRules(db)
        if (oldVersion < 3) createAiStore(db)
    }

    /** Local-model results (encrypted JSON): proposals per format, self-tests. */
    private fun createAiStore(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE ai_store (
              key TEXT PRIMARY KEY,
              iv BLOB NOT NULL,
              json BLOB NOT NULL,
              updated_at INTEGER NOT NULL
            )
            """.trimIndent(),
        )
    }

    fun aiPut(key: String, json: String) {
        require(key.length in 1..128 && json.length < 20_000) { "bad ai entry" }
        val sealed = KeystoreCrypto.encrypt(json.toByteArray())
        writableDatabase.insertWithOnConflict(
            "ai_store",
            null,
            ContentValues().apply {
                put("key", key)
                put("iv", sealed.iv)
                put("json", sealed.ciphertext)
                put("updated_at", System.currentTimeMillis())
            },
            SQLiteDatabase.CONFLICT_REPLACE,
        )
    }

    /**
     * Compare-and-set: writes [json] under [key] only if its value is still
     * [expected] (null: no entry), in one transaction (and one at a time in
     * this process, where every engine lives). False when another writer
     * changed it first: the caller reads again and retries. Values are
     * compared decrypted (each write has a fresh IV).
     */
    @Synchronized
    fun aiUpdate(key: String, expected: String?, json: String): Boolean {
        require(key.length in 1..128 && json.length < 20_000) { "bad ai entry" }
        val db = writableDatabase
        db.beginTransaction()
        try {
            val current = db.rawQuery("SELECT iv, json FROM ai_store WHERE key = ?", arrayOf(key)).use { c ->
                if (c.moveToFirst()) String(KeystoreCrypto.decrypt(c.getBlob(0), c.getBlob(1))) else null
            }
            if (current != expected) return false
            val sealed = KeystoreCrypto.encrypt(json.toByteArray())
            db.insertWithOnConflict(
                "ai_store",
                null,
                ContentValues().apply {
                    put("key", key)
                    put("iv", sealed.iv)
                    put("json", sealed.ciphertext)
                    put("updated_at", System.currentTimeMillis())
                },
                SQLiteDatabase.CONFLICT_REPLACE,
            )
            db.setTransactionSuccessful()
            return true
        } finally {
            db.endTransaction()
        }
    }

    fun aiDelete(key: String) {
        writableDatabase.delete("ai_store", "key = ?", arrayOf(key))
    }

    /** Entries whose key starts with [prefix] (letters, digits, ':', '-', '.', '_'). */
    fun aiGet(prefix: String): Map<String, String> {
        require(Regex("^[A-Za-z0-9:._-]{0,128}$").matches(prefix)) { "bad prefix" }
        val out = linkedMapOf<String, String>()
        readableDatabase.rawQuery(
            "SELECT key, iv, json FROM ai_store WHERE substr(key, 1, ?) = ? ORDER BY updated_at",
            arrayOf(prefix.length.toString(), prefix),
        ).use { c ->
            while (c.moveToNext()) out[c.getString(0)] = String(KeystoreCrypto.decrypt(c.getBlob(1), c.getBlob(2)))
        }
        return out
    }

    /** Confirmed template rules (encrypted JSON), one per format signature. */
    private fun createRules(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE rules (
              id TEXT PRIMARY KEY,
              iv BLOB NOT NULL,
              json BLOB NOT NULL,
              created_at INTEGER NOT NULL
            )
            """.trimIndent(),
        )
    }

    fun saveRule(id: String, json: String) {
        require(id.length in 1..64 && json.length < 20_000) { "bad rule" }
        val sealed = KeystoreCrypto.encrypt(json.toByteArray())
        writableDatabase.insertWithOnConflict(
            "rules",
            null,
            ContentValues().apply {
                put("id", id)
                put("iv", sealed.iv)
                put("json", sealed.ciphertext)
                put("created_at", System.currentTimeMillis())
            },
            SQLiteDatabase.CONFLICT_REPLACE,
        )
    }

    fun deleteRule(id: String) {
        writableDatabase.delete("rules", "id = ?", arrayOf(id))
    }

    fun rules(): List<String> {
        val out = mutableListOf<String>()
        readableDatabase.rawQuery("SELECT iv, json FROM rules ORDER BY created_at", null).use { c ->
            while (c.moveToNext()) out += String(KeystoreCrypto.decrypt(c.getBlob(0), c.getBlob(1)))
        }
        return out
    }

    /** Processed events with bodies, for grouping by format and re-parsing. */
    fun events(limit: Int): List<Map<String, Any?>> {
        val t0 = System.currentTimeMillis()
        val out = mutableListOf<Map<String, Any?>>()
        readableDatabase.rawQuery(
            "SELECT id, source, received_at, iv, payload, result_iv, result FROM events " +
                "WHERE status = 'processed' ORDER BY received_at DESC, id DESC LIMIT ?",
            arrayOf(limit.toString()),
        ).use { c ->
            while (c.moveToNext()) {
                val json = JSONObject(String(KeystoreCrypto.decrypt(c.getBlob(3), c.getBlob(4))))
                out += mapOf(
                    "id" to c.getLong(0),
                    "source" to c.getString(1),
                    "receivedAt" to c.getLong(2),
                    "sentAt" to json.optLong("sentAt", c.getLong(2)),
                    "sender" to json.getString("sender"),
                    "body" to json.getString("body"),
                    "result" to String(KeystoreCrypto.decrypt(c.getBlob(5), c.getBlob(6))),
                )
            }
        }
        android.util.Log.i("MoneyCapture", "events: ${out.size} rows in ${System.currentTimeMillis() - t0}ms")
        return out
    }

    /**
     * Every message with an id above [afterId], oldest id first, at most
     * [limit] (T16, a backup with "Include message texts" pages through
     * them all): pending and read ones, with the reading of a read one. A
     * row that cannot be decrypted is left out.
     */
    fun exportEvents(afterId: Long, limit: Int): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        readableDatabase.rawQuery(
            "SELECT id, source, received_at, iv, payload, status, result_iv, result FROM events " +
                "WHERE id > ? AND status IN ('pending', 'processed') ORDER BY id LIMIT ?",
            arrayOf(afterId.toString(), limit.toString()),
        ).use { c ->
            while (c.moveToNext()) {
                try {
                    val json = JSONObject(String(KeystoreCrypto.decrypt(c.getBlob(3), c.getBlob(4))))
                    val result = if (c.isNull(7)) null else String(KeystoreCrypto.decrypt(c.getBlob(6), c.getBlob(7)))
                    out += mapOf(
                        "id" to c.getLong(0),
                        "source" to c.getString(1),
                        "receivedAt" to c.getLong(2),
                        "sentAt" to json.optLong("sentAt", c.getLong(2)),
                        "sender" to json.getString("sender"),
                        "body" to json.getString("body"),
                        "status" to c.getString(5),
                        "result" to result,
                    )
                } catch (e: Exception) {
                    android.util.Log.w("MoneyCapture", "export: row skipped (${e.javaClass.simpleName})")
                }
            }
        }
        return out
    }

    /**
     * Reserves the next [count] ids (T16), in one transaction: the base (the
     * highest id given so far) is returned and the counter raised past
     * base + [count], so no SMS captured meanwhile takes one of them. A
     * restore from another install moves the backup's message ids by the
     * base before it writes anything.
     */
    fun reserveBlock(count: Long): Long {
        require(count >= 0) { "count" }
        val db = writableDatabase
        db.beginTransaction()
        try {
            val seq = db.rawQuery("SELECT seq FROM sqlite_sequence WHERE name = 'events'", null).use { c ->
                if (c.moveToFirst()) c.getLong(0) else null
            }
            val max = db.rawQuery("SELECT max(id) FROM events", null).use { c ->
                if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else 0L
            }
            val base = maxOf(seq ?: 0L, max)
            if (seq == null) {
                db.execSQL("INSERT INTO sqlite_sequence (name, seq) VALUES ('events', ?)", arrayOf(base + count))
            } else {
                db.execSQL("UPDATE sqlite_sequence SET seq = ? WHERE name = 'events'", arrayOf(base + count))
            }
            db.setTransactionSuccessful()
            return base
        } finally {
            db.endTransaction()
        }
    }

    /** The stored messages with these ids (any status), for a transaction's detail sheet. */
    fun messages(ids: List<Long>): List<Map<String, Any?>> {
        if (ids.isEmpty()) return emptyList()
        val out = mutableListOf<Map<String, Any?>>()
        readableDatabase.rawQuery(
            "SELECT id, source, received_at, iv, payload FROM events " +
                "WHERE id IN (${ids.joinToString(",") { "?" }})",
            ids.map { it.toString() }.toTypedArray(),
        ).use { c ->
            while (c.moveToNext()) {
                // One unreadable row (key gone, bad payload) is left out; the
                // others are still returned. No content in logs.
                try {
                    val json = JSONObject(String(KeystoreCrypto.decrypt(c.getBlob(3), c.getBlob(4))))
                    out += mapOf(
                        "id" to c.getLong(0),
                        "source" to c.getString(1),
                        "receivedAt" to c.getLong(2),
                        "sentAt" to json.optLong("sentAt", c.getLong(2)),
                        "sender" to json.getString("sender"),
                        "body" to json.getString("body"),
                    )
                } catch (e: Exception) {
                    android.util.Log.w("MoneyCapture", "messages: row ${c.getLong(0)} unreadable (${e.javaClass.simpleName})")
                }
            }
        }
        return out
    }

    data class Raw(val sender: String, val body: String, val sentAt: Long)

    /** @return true if inserted, false if this message was already queued. */
    fun enqueueSms(source: String, sms: Raw, receivedAt: Long): Boolean {
        // Seconds precision: inbox `date_sent` and SmsMessage.timestampMillis
        // come from the same service-centre timestamp. Verify on device (P0).
        val identity = "${SmsFilter.senderCore(sms.sender)}\n${sms.body}\n${sms.sentAt / 1000}"
        val hash = KeystoreCrypto.hmacHex(identity.toByteArray())
        val json = JSONObject()
            .put("sender", sms.sender)
            .put("body", sms.body)
            .put("sentAt", sms.sentAt)
            .toString()
        val sealed = KeystoreCrypto.encrypt(json.toByteArray())
        val values = ContentValues().apply {
            put("hash", hash)
            put("source", source)
            put("received_at", receivedAt)
            put("iv", sealed.iv)
            put("payload", sealed.ciphertext)
            put("created_at", System.currentTimeMillis())
        }
        return writableDatabase.insertWithOnConflict(
            "events", null, values, SQLiteDatabase.CONFLICT_IGNORE,
        ) != -1L
    }

    /**
     * Messages from a backup made with "Include message texts" (T16), under
     * their own ids (the restored ledger names them `sms:<id>`), sealed
     * with this phone's keys. A message already here (same id, or the same
     * message by its hash) is left as it is. Returns how many were added.
     */
    fun restoreEvents(rows: List<RestoredEvent?>): Int {
        val db = writableDatabase
        var added = 0
        db.beginTransaction()
        try {
            for (r in rows) {
                if (r == null) continue
                val identity = "${SmsFilter.senderCore(r.sender)}\n${r.body}\n${r.sentAt / 1000}"
                val payload = KeystoreCrypto.encrypt(
                    JSONObject().put("sender", r.sender).put("body", r.body).put("sentAt", r.sentAt).toString().toByteArray(),
                )
                val values = ContentValues().apply {
                    put("id", r.id)
                    put("hash", KeystoreCrypto.hmacHex(identity.toByteArray()))
                    put("source", r.source)
                    put("received_at", r.receivedAt)
                    put("iv", payload.iv)
                    put("payload", payload.ciphertext)
                    put("status", r.status)
                    if (r.result != null) {
                        val sealed = KeystoreCrypto.encrypt(r.result.toByteArray())
                        put("result_iv", sealed.iv)
                        put("result", sealed.ciphertext)
                    }
                    put("created_at", System.currentTimeMillis())
                }
                if (db.insertWithOnConflict("events", null, values, SQLiteDatabase.CONFLICT_IGNORE) != -1L) added++
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return added
    }

    /** One restored message, checked ([from]): nothing a backup says is trusted blindly. */
    data class RestoredEvent(
        val id: Long,
        val source: String,
        val sender: String,
        val body: String,
        val sentAt: Long,
        val receivedAt: Long,
        val status: String,
        val result: String?,
    ) {
        companion object {
            /** [from], or null for a row that fails a check (skipped, not the whole batch). */
            fun orNull(m: Map<*, *>): RestoredEvent? = try {
                from(m)
            } catch (e: IllegalArgumentException) {
                null
            }

            fun from(m: Map<*, *>): RestoredEvent {
                val id = (m["id"] as? Number)?.toLong() ?: throw IllegalArgumentException("id")
                val source = m["source"] as? String ?: throw IllegalArgumentException("source")
                val sender = m["sender"] as? String ?: throw IllegalArgumentException("sender")
                val body = m["body"] as? String ?: throw IllegalArgumentException("body")
                val status = m["status"] as? String ?: throw IllegalArgumentException("status")
                val result = m["result"] as? String
                require(id > 0) { "id" }
                require(source in setOf("sms-live", "sms-history")) { "source" }
                require(sender.length in 1..64 && body.length in 1..4_000) { "message size" }
                require(status in setOf("pending", "processed", "rejected")) { "status" }
                require(result == null || result.length < 10_000) { "result size" }
                return RestoredEvent(
                    id,
                    source,
                    sender,
                    body,
                    (m["sentAt"] as? Number)?.toLong() ?: throw IllegalArgumentException("sentAt"),
                    (m["receivedAt"] as? Number)?.toLong() ?: throw IllegalArgumentException("receivedAt"),
                    status,
                    result,
                )
            }
        }
    }

    /**
     * Keeps the next queue ids above [atLeast] (T16): after a restore the
     * ledger already names messages up to it, so a new SMS must not take one
     * of their ids. Only ever raises the counter.
     */
    fun reserveIds(atLeast: Long) {
        require(atLeast >= 0) { "atLeast" }
        val db = writableDatabase
        db.beginTransaction()
        try {
            val seq = db.rawQuery("SELECT seq FROM sqlite_sequence WHERE name = 'events'", null).use { c ->
                if (c.moveToFirst()) c.getLong(0) else null
            }
            when {
                seq == null -> db.execSQL("INSERT INTO sqlite_sequence (name, seq) VALUES ('events', ?)", arrayOf(atLeast))
                seq < atLeast -> db.execSQL("UPDATE sqlite_sequence SET seq = ? WHERE name = 'events'", arrayOf(atLeast))
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun pending(limit: Int): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        readableDatabase.rawQuery(
            "SELECT id, source, received_at, iv, payload FROM events " +
                "WHERE status = 'pending' ORDER BY received_at, id LIMIT ?",
            arrayOf(limit.toString()),
        ).use { c ->
            while (c.moveToNext()) {
                val json = JSONObject(String(KeystoreCrypto.decrypt(c.getBlob(3), c.getBlob(4))))
                out += mapOf(
                    "id" to c.getLong(0),
                    "source" to c.getString(1),
                    "receivedAt" to c.getLong(2),
                    "sender" to json.getString("sender"),
                    "body" to json.getString("body"),
                    // Rows queued before sentAt was stored fall back to receivedAt.
                    "sentAt" to json.optLong("sentAt", c.getLong(2)),
                )
            }
        }
        return out
    }

    /** Idempotent: completing an already-completed row just overwrites it. */
    fun complete(id: Long, status: String, resultJson: String) {
        require(status == "processed" || status == "rejected")
        val sealed = KeystoreCrypto.encrypt(resultJson.toByteArray())
        writableDatabase.update(
            "events",
            ContentValues().apply {
                put("status", status)
                put("result_iv", sealed.iv)
                put("result", sealed.ciphertext)
            },
            "id = ?",
            arrayOf(id.toString()),
        )
    }

    fun processed(limit: Int): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        readableDatabase.rawQuery(
            "SELECT id, received_at, result_iv, result FROM events " +
                "WHERE status = 'processed' ORDER BY received_at DESC, id DESC LIMIT ?",
            arrayOf(limit.toString()),
        ).use { c ->
            while (c.moveToNext()) {
                out += mapOf(
                    "id" to c.getLong(0),
                    "receivedAt" to c.getLong(1),
                    "result" to String(KeystoreCrypto.decrypt(c.getBlob(2), c.getBlob(3))),
                )
            }
        }
        return out
    }

    /**
     * Re-seals v1 rows (Keystore key) with the data key, in small transactions.
     * Idempotent and safe to interrupt. Returns the number of rows migrated.
     */
    fun migrateToDataKey(): Int {
        // table, key column, then (iv, ciphertext) column pairs
        val specs = listOf(
            Triple("events", "id", listOf("iv" to "payload", "result_iv" to "result")),
            Triple("rules", "id", listOf("iv" to "json")),
            Triple("ai_store", "key", listOf("iv" to "json")),
        )
        var total = 0
        val db = writableDatabase
        for ((table, key, pairs) in specs) {
            for ((ivCol, ctCol) in pairs) {
                while (true) {
                    val batch = mutableListOf<Triple<String, ByteArray, ByteArray>>()
                    db.rawQuery(
                        "SELECT $key, $ivCol, $ctCol FROM $table WHERE length($ivCol) = 12 LIMIT 100",
                        null,
                    ).use { c ->
                        while (c.moveToNext()) batch += Triple(c.getString(0), c.getBlob(1), c.getBlob(2))
                    }
                    if (batch.isEmpty()) break
                    db.beginTransaction()
                    try {
                        for ((k, iv, ct) in batch) {
                            val sealed = KeystoreCrypto.encrypt(KeystoreCrypto.decrypt(iv, ct))
                            db.update(
                                table,
                                ContentValues().apply {
                                    put(ivCol, sealed.iv)
                                    put(ctCol, sealed.ciphertext)
                                },
                                // Skip rows rewritten since the SELECT (already v2).
                                "$key = ? AND length($ivCol) = 12",
                                arrayOf(k),
                            )
                        }
                        db.setTransactionSuccessful()
                    } finally {
                        db.endTransaction()
                    }
                    total += batch.size
                }
            }
        }
        return total
    }

    fun counts(): Map<String, Int> {
        val out = mutableMapOf("pending" to 0, "processed" to 0, "rejected" to 0)
        readableDatabase.rawQuery(
            "SELECT status, COUNT(*) FROM events GROUP BY status", null,
        ).use { c -> while (c.moveToNext()) out[c.getString(0)] = c.getInt(1) }
        return out
    }
}
