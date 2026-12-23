package will.neurohelp.help.capture

import android.content.ContentValues
import android.content.Context
import android.content.SharedPreferences
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import java.security.MessageDigest

/**
 * Zwischenlager fuer gelesene Benachrichtigungen (docs/APP-EINGANG.md).
 *
 * Der Dienst, der die Benachrichtigungen liest, laeuft ohne Flutter – auch
 * wenn Neurohelp geschlossen ist. Er legt sie hier ab, und die App holt sie
 * beim naechsten Oeffnen ab ([drain]). Eine eigene kleine Datenbank statt
 * der Datenbank der App: Zwei Prozessteile, die in dieselbe SQLite-Datei
 * schreiben, sind eine Quelle fuer kaputte Daten.
 *
 * Grenzen, damit nichts ueberlaeuft: hoechstens [MAX_ITEMS] Eintraege, Texte
 * auf [MAX_TEXT] Zeichen gekuerzt, doppelte Meldungen (WhatsApp schickt
 * dieselbe Nachricht gern mehrmals) nur einmal.
 */
class CaptureStore private constructor(context: Context) :
    SQLiteOpenHelper(context, "capture.db", null, 1) {

    private val prefs: SharedPreferences =
        context.getSharedPreferences("neurohelp_capture", Context.MODE_PRIVATE)

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE items (
              id         INTEGER PRIMARY KEY AUTOINCREMENT,
              package    TEXT    NOT NULL,
              title      TEXT,
              text       TEXT,
              posted_at  INTEGER NOT NULL,
              hash       TEXT    NOT NULL UNIQUE
            )
            """.trimIndent(),
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit

    // ------------------------------------------------------- Einstellungen

    /** Der Hauptschalter. Aus heisst: es wird gar nichts gelesen. */
    var enabled: Boolean
        get() = prefs.getBoolean("enabled", false)
        set(value) {
            prefs.edit().putBoolean("enabled", value).apply()
        }

    /** Modus je App: "off", "suggest" oder "task". Fehlt = "off". */
    fun modeFor(packageName: String): String =
        prefs.getString("mode:$packageName", MODE_OFF) ?: MODE_OFF

    fun setMode(packageName: String, mode: String) {
        val clean = if (mode == MODE_SUGGEST || mode == MODE_TASK) mode else MODE_OFF
        prefs.edit().apply {
            if (clean == MODE_OFF) remove("mode:$packageName") else putString("mode:$packageName", clean)
        }.apply()
    }

    fun modes(): Map<String, String> =
        prefs.all.filterKeys { it.startsWith("mode:") }
            .mapKeys { it.key.removePrefix("mode:") }
            .mapValues { it.value as? String ?: MODE_OFF }

    /** Merkt sich, welche Apps zuletzt Benachrichtigungen geschickt haben. */
    fun markSeen(packageName: String, at: Long) {
        val key = "seen:$packageName"
        // Nur einmal pro Stunde schreiben – sonst schreibt jede einzelne
        // Benachrichtigung auf den Speicher.
        if (at - prefs.getLong(key, 0L) > 3_600_000L) prefs.edit().putLong(key, at).apply()
    }

    fun seen(): Map<String, Long> =
        prefs.all.filterKeys { it.startsWith("seen:") }
            .mapKeys { it.key.removePrefix("seen:") }
            .mapValues { (it.value as? Long) ?: 0L }

    // ------------------------------------------------------------- Lager

    @Synchronized
    fun add(packageName: String, title: String?, text: String?, postedAt: Long) {
        val cleanTitle = clean(title, MAX_TITLE)
        val cleanText = clean(text, MAX_TEXT)
        val id = idFor(packageName, title, text) ?: return

        val db = writableDatabase
        val values = ContentValues().apply {
            put("package", packageName)
            put("title", cleanTitle)
            put("text", cleanText)
            put("posted_at", postedAt)
            put("hash", id)
        }
        db.insertWithOnConflict("items", null, values, SQLiteDatabase.CONFLICT_IGNORE)
        // Aelteste wegwerfen, wenn es zu viele werden. Wer drei Wochen nicht
        // reinschaut, braucht nicht alle 3000 Nachrichten als Vorschlag.
        db.execSQL(
            "DELETE FROM items WHERE id NOT IN (SELECT id FROM items ORDER BY id DESC LIMIT $MAX_ITEMS)",
        )
    }

    /**
     * Alles, was im Lager liegt – aelteste zuerst. Bleibt liegen, bis die
     * App es mit [remove] abholt: Ein Vorschlag, den der User heute nicht
     * anschaut, soll morgen noch da sein.
     */
    @Synchronized
    fun list(): List<Map<String, Any?>> {
        val result = mutableListOf<Map<String, Any?>>()
        readableDatabase.query("items", null, null, null, null, null, "id ASC").use { c ->
            while (c.moveToNext()) {
                result.add(
                    mapOf(
                        "package" to c.getString(c.getColumnIndexOrThrow("package")),
                        "title" to c.getString(c.getColumnIndexOrThrow("title")),
                        "text" to c.getString(c.getColumnIndexOrThrow("text")),
                        "postedAt" to c.getLong(c.getColumnIndexOrThrow("posted_at")),
                        "id" to c.getString(c.getColumnIndexOrThrow("hash")),
                    ),
                )
            }
        }
        return result
    }

    /** Entfernt abgeholte oder verworfene Eintraege. */
    @Synchronized
    fun remove(ids: List<String>) {
        if (ids.isEmpty()) return
        val db = writableDatabase
        db.beginTransaction()
        try {
            for (id in ids) db.delete("items", "hash = ?", arrayOf(id))
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    @Synchronized
    fun clear() {
        writableDatabase.delete("items", null, null)
    }

    /** Alles weg – Einstellungen und Lager. Fuer "Konto loeschen". */
    @Synchronized
    fun wipe() {
        clear()
        prefs.edit().clear().apply()
    }

    /** Die Id eines Eintrags. `null`, wenn nichts drinsteht. */
    fun idFor(packageName: String, title: String?, text: String?): String? {
        val cleanTitle = clean(title, MAX_TITLE)
        val cleanText = clean(text, MAX_TEXT)
        if (cleanTitle == null && cleanText == null) return null
        return hash("$packageName\u0000$cleanTitle\u0000$cleanText")
    }

    private fun clean(value: String?, max: Int): String? =
        value?.trim()?.take(max)?.ifBlank { null }

    private fun hash(value: String): String =
        MessageDigest.getInstance("SHA-256").digest(value.toByteArray())
            .joinToString("") { "%02x".format(it) }

    companion object {
        const val MODE_OFF = "off"
        const val MODE_SUGGEST = "suggest"
        const val MODE_TASK = "task"

        private const val MAX_ITEMS = 500
        private const val MAX_TITLE = 200
        private const val MAX_TEXT = 2000

        @Volatile
        private var instance: CaptureStore? = null

        fun get(context: Context): CaptureStore =
            instance ?: synchronized(this) {
                instance ?: CaptureStore(context.applicationContext).also { instance = it }
            }
    }
}
