package will.neurohelp.help.update

import android.app.Activity
import android.app.DownloadManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import will.neurohelp.help.diagnostics.DiagnosticLog
import java.io.IOException
import java.lang.ref.WeakReference
import java.security.MessageDigest

/**
 * Laden und Einspielen eines Updates, das ohne geöffnete App zu Ende läuft
 * (docs/UPDATES.md).
 *
 *  1. [start]: Der DownloadManager von Android lädt die APK. Er läuft im
 *     System weiter, auch wenn Neurohelp geschlossen wird, setzt nach einem
 *     Netzwechsel selbst wieder auf und zeigt den Fortschritt an.
 *  2. [onDownloadComplete]: Prüfsumme rechnen, Übergabe an den
 *     PackageInstaller. Ab Android 12 ohne Rückfrage, wenn Neurohelp sich
 *     zuletzt selbst installiert hat. Sonst fragt Android einmal nach: bei
 *     offener App sofort, sonst über eine Benachrichtigung.
 *  3. [onReplaced]: Die neue Version meldet, dass sie da ist.
 *
 * Der Stand liegt in einer eigenen Preferences-Datei, damit die App nach dem
 * Öffnen sieht, wie weit das Update ist. Hängengebliebene Stände (Rückfrage
 * weggewischt, App unterwegs beendet) erkennt [progress] und macht den Weg
 * für "Erneut versuchen" frei.
 *
 * Sicherheit: Android installiert ein Update nur, wenn es mit demselben
 * Schlüssel signiert ist wie die installierte App und keine kleinere
 * Versionsnummer hat. Zusätzlich muss die SHA-256-Prüfsumme stimmen, die
 * GitHub zu jeder Datei angibt.
 */
object UpdateInstaller {
    private const val FILE_NAME = "neurohelp-update.apk"

    /** Länger "installing" heißt: unterwegs abgebrochen. */
    private const val INSTALL_STALE_MS = 3 * 60 * 1000L

    private const val IDLE = "idle"
    private const val DOWNLOADING = "downloading"
    private const val INSTALLING = "installing"
    private const val CONFIRM = "confirm"
    private const val DONE = "done"
    private const val FAILED = "failed"

    /** Die sichtbare Activity – nur sie darf die Rückfrage öffnen. */
    @Volatile
    private var foreground: WeakReference<Activity>? = null

    /** Meldet Änderungen an Flutter, solange die App offen ist. */
    @Volatile
    var listener: ((Map<String, Any?>) -> Unit)? = null

    /** Rückfrage von Android, die noch gezeigt werden muss. */
    @Volatile
    private var pendingConfirm: Intent? = null

    private val main = Handler(Looper.getMainLooper())

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences("neurohelp_update_install", Context.MODE_PRIVATE)

    private fun downloads(context: Context): DownloadManager =
        context.getSystemService(DownloadManager::class.java)

    private fun state(context: Context): String =
        prefs(context).getString("state", IDLE) ?: IDLE

    /**
     * Läuft gerade ein Update, an das niemand erinnert werden muss? Die
     * Rückfrage von Android zählt nicht: Sie kann weggewischt worden sein.
     */
    fun isBusy(context: Context): Boolean =
        progress(context)["state"] in listOf(DOWNLOADING, INSTALLING)

    // ---------------------------------------------------------------- Start

    /** Stößt den Download an. Läuft derselbe schon, läuft er weiter. */
    fun start(context: Context, version: String, apk: ApkAsset) {
        val p = prefs(context)
        val running = p.getLong("id", -1L)
        if (state(context) == DOWNLOADING && p.getString("url", null) == apk.url) {
            val download = query(context, running)
            if (download != null && download.status != DownloadManager.STATUS_FAILED) {
                publish(context)
                return
            }
        }
        val dir = context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            ?: throw IOException("Gerade ist kein Speicherplatz für den Download verfügbar.")

        // Alles vom letzten Versuch weg: Download, nie beantwortete
        // Rückfrage, Dateien (auch die von Versionen bis 0.8.1).
        discard(context)
        dir.listFiles()?.filter { it.name.endsWith(".apk") }?.forEach { it.delete() }

        val request = DownloadManager.Request(Uri.parse(apk.url))
            .setTitle("Neurohelp $version")
            .setDescription("App-Update wird geladen")
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
            .setAllowedOverMetered(true)
            .setAllowedOverRoaming(true)
            .setMimeType("application/vnd.android.package-archive")
            .setDestinationInExternalFilesDir(context, Environment.DIRECTORY_DOWNLOADS, FILE_NAME)
        val id = downloads(context).enqueue(request)
        p.edit()
            .putString("state", DOWNLOADING)
            .putLong("id", id)
            .putString("url", apk.url)
            .putString("sha256", apk.sha256)
            .putString("version", version)
            .putLong("size", apk.size)
            .apply()
        DiagnosticLog.log("INFO", "update", "Download gestartet: ${apk.name}")
        UpdateNotifications.cancelReminder(context)
        publish(context)
    }

    fun cancel(context: Context) {
        discard(context)
        publish(context)
    }

    /** Bricht ab, was läuft, und setzt den Stand zurück. */
    private fun discard(context: Context) {
        val p = prefs(context)
        removeDownload(context, p.getLong("id", -1L))
        abandonSession(context)
        pendingConfirm = null
        p.edit().clear().commit()
        UpdateNotifications.cancelInstall(context)
    }

    /** Entfernt Eintrag und Datei. */
    private fun removeDownload(context: Context, id: Long) {
        if (id >= 0) runCatching { downloads(context).remove(id) }
    }

    // ---------------------------------------------------------------- Stand

    private class Download(val status: Int, val received: Long, val total: Long, val reason: Int)

    private fun query(context: Context, id: Long): Download? {
        if (id < 0) return null
        return try {
            downloads(context).query(DownloadManager.Query().setFilterById(id))?.use { c ->
                if (!c.moveToFirst()) return null
                fun column(name: String) = c.getLong(c.getColumnIndexOrThrow(name))
                Download(
                    column(DownloadManager.COLUMN_STATUS).toInt(),
                    column(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR),
                    column(DownloadManager.COLUMN_TOTAL_SIZE_BYTES),
                    column(DownloadManager.COLUMN_REASON).toInt(),
                )
            }
        } catch (_: Exception) {
            null
        }
    }

    /** Der Stand für Flutter. Räumt nebenbei auf, was hängen geblieben ist. */
    fun progress(context: Context): Map<String, Any?> {
        val p = prefs(context)
        var received = 0L
        var total = p.getLong("size", 0L)
        var waiting = false

        when (val state = state(context)) {
            DOWNLOADING -> {
                val id = p.getLong("id", -1L)
                val download = query(context, id)
                when (download?.status) {
                    // In der Benachrichtigung abgebrochen oder Speicher geleert.
                    null -> fail(context, "Der Download wurde abgebrochen.", inBackground = false)
                    DownloadManager.STATUS_FAILED ->
                        fail(context, downloadFailure(download.reason), inBackground = false)
                    // "Fertig" verpasst? Dann hier weitermachen, aber nicht
                    // auf dem UI-Thread.
                    DownloadManager.STATUS_SUCCESSFUL -> {
                        received = download.received
                        val app = context.applicationContext
                        Thread { onDownloadComplete(app, id) }.start()
                    }
                    else -> {
                        received = download.received
                        if (download.total > 0) total = download.total
                        waiting = download.status != DownloadManager.STATUS_RUNNING
                    }
                }
            }
            INSTALLING, CONFIRM -> stuckMessage(context, state)?.let {
                fail(context, it, inBackground = false)
            }
        }
        return mapOf(
            "state" to state(context),
            "received" to received,
            "total" to total,
            "waiting" to waiting,
            "message" to p.getString("message", null),
        )
    }

    /** Hängt das Update fest? Dann, warum. */
    private fun stuckMessage(context: Context, state: String): String? {
        val p = prefs(context)
        val session = p.getInt("session", -1)
        val alive = session >= 0 && runCatching {
            context.packageManager.packageInstaller.getSessionInfo(session) != null
        }.getOrDefault(true)

        if (state == CONFIRM) {
            // Android hat die Sitzung verworfen, ohne sich zu melden.
            return if (alive) null else ABORTED
        }
        val old = System.currentTimeMillis() - p.getLong("since", 0L) > INSTALL_STALE_MS
        // Eine nie übergebene Sitzung bleibt bestehen, wenn die App mittendrin
        // beendet wurde. Von allein passiert dann nichts mehr.
        val handedOver = alive && p.getBoolean("committed", false)
        return if (old && !handedOver) "Das Update wurde unterbrochen." else null
    }

    private fun publish(context: Context) {
        val target = listener ?: return
        val map = progress(context)
        main.post { target(map) }
    }

    private const val ABORTED = "Die Installation wurde abgebrochen."

    private fun downloadFailure(reason: Int): String = when (reason) {
        DownloadManager.ERROR_INSUFFICIENT_SPACE -> "Zu wenig Speicherplatz für das Update."
        DownloadManager.ERROR_HTTP_DATA_ERROR,
        DownloadManager.ERROR_CANNOT_RESUME,
        -> "Der Download wurde unterbrochen."
        DownloadManager.ERROR_TOO_MANY_REDIRECTS,
        DownloadManager.ERROR_UNHANDLED_HTTP_CODE,
        -> "GitHub hat den Download abgelehnt."
        in 400..599 -> "Der Download hat nicht geklappt (HTTP $reason)."
        else -> "Der Download hat nicht geklappt ($reason)."
    }

    private fun installFailure(status: Int, detail: String?): String = when (status) {
        PackageInstaller.STATUS_FAILURE_ABORTED -> ABORTED
        PackageInstaller.STATUS_FAILURE_BLOCKED -> "Android hat die Installation blockiert."
        PackageInstaller.STATUS_FAILURE_INVALID -> "Die geladene Datei ist ungültig."
        PackageInstaller.STATUS_FAILURE_STORAGE -> "Zu wenig Speicherplatz für das Update."
        PackageInstaller.STATUS_FAILURE_CONFLICT,
        PackageInstaller.STATUS_FAILURE_INCOMPATIBLE,
        -> "Das Update passt nicht zur installierten App. Lade die Datei einmal von Hand " +
            "von GitHub. Sichere vorher deine Einträge (Einstellungen → Sicherung)."
        else -> "Die Installation hat nicht geklappt." + (detail?.let { " ($it)" } ?: "")
    }

    /** [inBackground]: Ist die App zu, sagt eine Benachrichtigung Bescheid. */
    private fun fail(context: Context, message: String, inBackground: Boolean = true) {
        DiagnosticLog.log("FEHLER", "update", message)
        val p = prefs(context)
        val id = p.getLong("id", -1L)
        p.edit().putString("state", FAILED).putString("message", message).commit()
        removeDownload(context, id)
        abandonSession(context)
        if (inBackground && foreground?.get() == null) UpdateNotifications.failed(context, message)
        publish(context)
    }

    private fun abandonSession(context: Context) {
        val p = prefs(context)
        val id = p.getInt("session", -1)
        if (id < 0) return
        // Zuerst vergessen: Android meldet das Verwerfen als "abgebrochen",
        // und das gilt dann nicht mehr dem aktuellen Versuch.
        p.edit().remove("session").commit()
        runCatching { context.packageManager.packageInstaller.abandonSession(id) }
    }

    // --------------------------------------------------------- Installation

    /** Nicht auf dem UI-Thread aufrufen: rechnet und kopiert die ganze APK. */
    fun onDownloadComplete(context: Context, id: Long) {
        val p = prefs(context)
        // Kann doppelt kommen (Meldung des Systems und [progress]) und auch
        // von fremden Apps: Nur der eigene, laufende Auftrag zählt.
        synchronized(this) {
            if (id < 0 || p.getLong("id", -2L) != id || state(context) != DOWNLOADING) return
            p.edit()
                .putString("state", INSTALLING)
                .putLong("since", System.currentTimeMillis())
                .commit()
        }
        publish(context)

        val download = query(context, id)
        if (download?.status != DownloadManager.STATUS_SUCCESSFUL) {
            fail(context, download?.let { downloadFailure(it.reason) } ?: "Der Download wurde abgebrochen.")
            return
        }
        try {
            install(context, id)
        } catch (error: Exception) {
            fail(context, error.message ?: error.javaClass.simpleName)
        } finally {
            // Der Installer hat seine eigene Kopie.
            removeDownload(context, id)
        }
    }

    private fun install(context: Context, downloadId: Long) {
        val p = prefs(context)
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(context.packageName)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                setInstallReason(PackageManager.INSTALL_REASON_USER)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                // Ohne Rückfrage, wenn Android es erlaubt.
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                setPackageSource(PackageInstaller.PACKAGE_SOURCE_DOWNLOADED_FILE)
            }
        }
        val sessionId = installer.createSession(params)
        p.edit().putInt("session", sessionId).commit()

        installer.openSession(sessionId).use { session ->
            // Gerechnet wird beim Schreiben, nicht vorher. Sonst könnte die
            // Datei zwischen Prüfen und Einspielen noch getauscht werden.
            val digest = MessageDigest.getInstance("SHA-256")
            var written = 0L
            ParcelFileDescriptor.AutoCloseInputStream(
                downloads(context).openDownloadedFile(downloadId),
            ).use { input ->
                session.openWrite("neurohelp.apk", 0, -1).use { output ->
                    val buffer = ByteArray(1 shl 16)
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        digest.update(buffer, 0, read)
                        output.write(buffer, 0, read)
                        written += read
                    }
                    session.fsync(output)
                }
            }
            val size = p.getLong("size", 0L)
            if (size > 0 && written != size) throw IOException("Der Download ist unvollständig.")
            val expected = p.getString("sha256", null)
            val actual = digest.digest().joinToString("") { "%02x".format(it) }
            if (expected != null && expected != actual) {
                throw IOException("Die Prüfsumme stimmt nicht, die Datei ist beschädigt.")
            }

            // Nicht exportierter Empfänger: Nur Android kann über diesen
            // PendingIntent antworten, keine fremde App.
            val intent = Intent(context, InstallResultReceiver::class.java)
                .setAction(InstallResultReceiver.ACTION)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
            val pending = PendingIntent.getBroadcast(context, sessionId, intent, flags)
            p.edit().putBoolean("committed", true).commit()
            session.commit(pending.intentSender)
        }
    }

    /** Antwort des PackageInstallers. */
    fun onInstallResult(context: Context, intent: Intent) {
        // Eine Antwort zu einem verworfenen Versuch darf den neuen nicht
        // anfassen.
        val session = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
        if (session != prefs(context).getInt("session", -2)) return

        when (val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> askUser(context, intent)
            PackageInstaller.STATUS_SUCCESS -> {
                // Meistens kommt das nicht mehr an: Android beendet die App
                // beim Ersetzen. Den Rest erledigt [onReplaced].
                prefs(context).edit().putString("state", DONE).commit()
                publish(context)
            }
            else -> fail(
                context,
                installFailure(status, intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)),
            )
        }
    }

    private fun askUser(context: Context, intent: Intent) {
        val confirm: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_INTENT)
        }
        if (confirm == null) {
            fail(context, "Android hat die Installation nicht angeboten.")
            return
        }
        confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        prefs(context).edit().putString("state", CONFIRM).commit()

        val activity = foreground?.get()
        if (activity != null && !activity.isFinishing) {
            main.post {
                try {
                    activity.startActivity(confirm)
                } catch (_: Exception) {
                    pendingConfirm = confirm
                }
            }
        } else {
            // Aus dem Hintergrund darf Android keine Fenster öffnen. Entweder
            // tippt der User auf die Benachrichtigung, oder die Rückfrage
            // kommt, sobald er die App öffnet.
            pendingConfirm = confirm
            UpdateNotifications.confirm(context, prefs(context).getString("version", null), confirm)
        }
        publish(context)
    }

    /** Die App wurde ersetzt; hier läuft schon die neue Version. */
    fun onReplaced(context: Context) {
        val version = UpdateCheck.currentVersion(context)
        val old = UpdateCheck.prefs(context)
        // Zweiter Fall: Das Update hat noch der Updater bis 0.8.1 gemacht.
        val wasOurs = state(context) != IDLE || old.getString("downloadVersion", null) == version

        discard(context)
        context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            ?.listFiles()?.filter { it.name.endsWith(".apk") }?.forEach { it.delete() }
        UpdateNotifications.cancelReminder(context)
        old.edit().apply {
            for (key in OLD_KEYS) remove(key)
        }.apply()

        if (wasOurs) UpdateNotifications.installed(context, version)
    }

    /** Was der Updater bis 0.8.1 gespeichert hat und niemand mehr liest. */
    private val OLD_KEYS = listOf(
        "state", "error", "interactive", "downloadId", "downloadVersion", "downloadSha256",
        "availableVersion", "availableNotes", "availableSize", "availableUrl", "availableSha256",
    )

    // ------------------------------------------------------------- Activity

    fun onResume(activity: Activity) {
        foreground = WeakReference(activity)
        val confirm = pendingConfirm ?: return
        pendingConfirm = null
        if (state(activity) != CONFIRM) return
        UpdateNotifications.cancelInstall(activity)
        try {
            activity.startActivity(confirm)
        } catch (_: Exception) {
            // Dann bleibt "Erneut versuchen" auf der Seite.
        }
    }

    fun onPause(activity: Activity) {
        if (foreground?.get() === activity) foreground = null
    }
}
