package will.neurohelp.help.diagnostics

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Das Fehlerprotokoll der App (docs/DIAGNOSE.md).
 *
 * Anlass: Die App startete auf einem Geraet nicht mehr, und es gab nichts,
 * woran sich das ablesen liess – keine Meldung, kein Log ohne PC und adb.
 *
 * Deshalb schreibt die App selbst mit, und zwar nativ: Das Protokoll steht,
 * bevor Flutter laeuft, und faengt auch Abstuerze, bei denen Flutter nie
 * ankommt. Beim naechsten Start kommt dazu, warum Android die App zuletzt
 * beendet hat (Absturz, eingefroren, Speicher).
 *
 * Wo es liegt: `Android/data/will.neurohelp.help/files/Protokoll/`. Wer sich
 * auskennt, holt es dort per USB oder adb. Alle anderen geben es in der App
 * weiter (Hilfe -> Fehlerprotokoll).
 *
 * Was drinsteht: nur technische Ereignisse – Startschritte, Fehler,
 * Stacktraces, Geraetemodell und Android-Version. Keine Inhalte aus
 * Aufgaben, Nachrichten oder Notizen. Das Protokoll verlaesst das Geraet nur,
 * wenn der User es selbst teilt, und ist nicht Teil der Android-Sicherung.
 */
object DiagnosticLog {
    private const val FOLDER = "Protokoll"
    private const val FILE = "neurohelp-protokoll.txt"
    private const val OLD_FILE = "neurohelp-protokoll.1.txt"

    /** Ab dieser Groesse wird die Datei zur alten, und eine neue beginnt. */
    private const val MAX_BYTES = 256 * 1024L

    /** So viel von einem ANR-Bericht kommt ins Protokoll. */
    private const val MAX_TRACE_CHARS = 16 * 1024

    private const val PREFS = "neurohelp_diagnostics"
    private const val KEY_LAST_EXIT = "lastExitTimestamp"

    private val writer = Executors.newSingleThreadExecutor()
    private val lock = Any()

    @Volatile
    private var folder: File? = null

    /**
     * Richtet das Protokoll ein. Aus [will.neurohelp.help.NeurohelpApplication],
     * so frueh wie moeglich.
     */
    fun install(context: Context) {
        val app = context.applicationContext
        // Bevorzugt der Ordner, den man per USB sieht. Ist der Speicher nicht
        // da, der app-private – Hauptsache, es wird mitgeschrieben.
        val external: File? = try {
            app.getExternalFilesDir(null)
        } catch (_: Exception) {
            null
        }
        val base = external ?: app.filesDir
        folder = base.resolve(FOLDER).apply { mkdirs() }

        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            // Synchron: Der Prozess ist gleich weg, ein Auftrag an den
            // Hintergrund-Thread kaeme nie an.
            try {
                appendNow("ABSTURZ", "native", "Unbehandelter Fehler im Thread \"${thread.name}\"", error)
            } catch (_: Throwable) {
                // Das Protokoll darf den Absturz nicht verschleiern.
            }
            previous?.uncaughtException(thread, error)
        }

        try {
            appendNow("INFO", "start", header(app), null)
        } catch (_: Exception) {
            // Ein volles oder fehlendes Speichermedium darf den Start nicht
            // verhindern – genau das soll das Protokoll ja aufklaeren.
        }
        // Im Hintergrund: Ein ANR-Bericht kann gross sein, und der Start
        // soll darauf nicht warten.
        writer.execute { recordPreviousExits(app) }
    }

    /** Eine Zeile anhaengen – im Hintergrund, der UI-Thread wartet nicht. */
    fun log(level: String, scope: String, message: String, error: Throwable? = null) {
        writer.execute {
            try {
                appendNow(level, scope, message, error)
            } catch (_: Exception) {
                // Kein Platz, Speicher nicht eingehaengt: dann eben ohne.
            }
        }
    }

    /** Fertig formatierter Text aus Flutter (Dart-Fehler samt Stack). */
    fun logText(level: String, scope: String, text: String) = log(level, scope, text, null)

    /** Alter und neuer Teil zusammen, das Neueste unten. */
    fun read(): String = synchronized(lock) {
        val dir = folder ?: return ""
        listOf(dir.resolve(OLD_FILE), dir.resolve(FILE))
            .filter { it.exists() }
            .joinToString("") { it.readText() }
    }

    /** Der Ordner fuer alle, die selbst nachsehen wollen. */
    fun location(): String? = folder?.absolutePath

    fun clear() {
        synchronized(lock) {
            val dir = folder ?: return
            dir.resolve(FILE).delete()
            dir.resolve(OLD_FILE).delete()
        }
    }

    // ------------------------------------------------------------- intern

    private fun appendNow(level: String, scope: String, message: String, error: Throwable?) {
        val dir = folder ?: return
        val text = buildString {
            append(timestamp(System.currentTimeMillis()))
            append(' ').append(level.padEnd(7))
            append(" [").append(scope).append("] ")
            append(message)
            append('\n')
            if (error != null) {
                val trace = StringWriter()
                error.printStackTrace(PrintWriter(trace))
                append(trace.toString().trimEnd()).append('\n')
            }
        }
        synchronized(lock) {
            val file = dir.resolve(FILE)
            if (file.length() > MAX_BYTES) {
                val old = dir.resolve(OLD_FILE)
                old.delete()
                file.renameTo(old)
            }
            file.appendText(text)
        }
    }

    private fun header(context: Context): String {
        val info = try {
            context.packageManager.getPackageInfo(context.packageName, 0)
        } catch (_: Exception) {
            null
        }
        val build = if (info == null) {
            "?"
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode.toString()
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toString()
        }
        return "===== App-Start · Neurohelp ${info?.versionName ?: "?"} ($build) · " +
            "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT}) · " +
            "${Build.MANUFACTURER} ${Build.MODEL} ====="
    }

    /**
     * Warum der Prozess zuletzt geendet hat – das Einzige, was nach einem
     * Absturz im Flutter-Kern (C++) oder einem Einfrieren noch bleibt. Gibt
     * Android erst ab Version 11 heraus.
     */
    private fun recordPreviousExits(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        try {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val seenUntil = prefs.getLong(KEY_LAST_EXIT, 0L)
            val manager = context.getSystemService(ActivityManager::class.java) ?: return
            val exits = manager.getHistoricalProcessExitReasons(context.packageName, 0, 10)
                .filter { it.timestamp > seenUntil }
                .sortedBy { it.timestamp }
            if (exits.isEmpty()) return

            for (exit in exits) {
                val level = when (exit.reason) {
                    ApplicationExitInfo.REASON_CRASH,
                    ApplicationExitInfo.REASON_CRASH_NATIVE,
                    ApplicationExitInfo.REASON_ANR,
                    ApplicationExitInfo.REASON_INITIALIZATION_FAILURE,
                    -> "FEHLER"
                    else -> "INFO"
                }
                val message = buildString {
                    append("Letztes Ende um ").append(timestamp(exit.timestamp)).append(": ")
                    append(reasonName(exit.reason))
                    exit.description?.takeIf { it.isNotBlank() }?.let { append(" – ").append(it) }
                    append(" (Status ").append(exit.status)
                    append(", Speicher ").append(exit.pss / 1024).append(" MB)")
                }
                appendNow(level, "vorher", message, null)

                // Bei einem Einfrieren liefert Android die Thread-Stacks mit.
                if (exit.reason == ApplicationExitInfo.REASON_ANR) {
                    val trace = try {
                        exit.traceInputStream?.bufferedReader()?.use { reader ->
                            val buffer = CharArray(MAX_TRACE_CHARS)
                            val read = reader.read(buffer)
                            if (read > 0) String(buffer, 0, read) else null
                        }
                    } catch (_: Exception) {
                        null
                    }
                    if (trace != null) appendNow("FEHLER", "vorher", "Thread-Stacks beim Einfrieren:\n$trace", null)
                }
            }
            prefs.edit().putLong(KEY_LAST_EXIT, exits.last().timestamp).apply()
        } catch (error: Exception) {
            try {
                appendNow("WARNUNG", "vorher", "Frühere Beendigungen nicht lesbar", error)
            } catch (_: Exception) {
                // Dann eben ohne.
            }
        }
    }

    private fun reasonName(reason: Int): String = when (reason) {
        ApplicationExitInfo.REASON_CRASH -> "Absturz (Java/Kotlin)"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "Absturz (nativ, z. B. Flutter-Kern)"
        ApplicationExitInfo.REASON_ANR -> "eingefroren (ANR)"
        ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "Start gescheitert"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "vom System beendet (wenig Speicher)"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "vom System beendet (zu viel Last)"
        ApplicationExitInfo.REASON_EXIT_SELF -> "selbst beendet"
        ApplicationExitInfo.REASON_SIGNALED -> "per Signal beendet"
        ApplicationExitInfo.REASON_USER_REQUESTED -> "vom User beendet"
        ApplicationExitInfo.REASON_USER_STOPPED -> "vom User gestoppt"
        ApplicationExitInfo.REASON_PERMISSION_CHANGE -> "Berechtigung geändert"
        ApplicationExitInfo.REASON_DEPENDENCY_DIED -> "abhängiger Prozess beendet"
        ApplicationExitInfo.REASON_OTHER -> "anderer Grund"
        else -> "Grund $reason"
    }

    private fun timestamp(millis: Long): String =
        SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.GERMANY).format(Date(millis))
}
