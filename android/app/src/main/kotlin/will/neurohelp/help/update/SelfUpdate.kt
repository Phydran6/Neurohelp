package will.neurohelp.help.update

import android.Manifest
import android.app.DownloadManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.workDataOf
import org.json.JSONObject
import will.neurohelp.help.capture.CaptureListenerService
import will.neurohelp.help.diagnostics.DiagnosticLog
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/**
 * Selbst-Update der APK ueber GitHub-Releases (docs/UPDATES.md).
 *
 * Alles hier laeuft ohne Flutter: Der Hintergrund-Job wird von Android auch
 * dann gestartet, wenn die App geschlossen ist, und nach einem Neustart des
 * Telefons wieder eingeplant (WorkManager). Flutter liest nur den Stand und
 * stoesst Dinge an.
 *
 * Ablauf:
 *  1. [UpdateWorker] fragt alle paar Stunden GitHub nach dem neuesten Release.
 *  2. Ist es neuer: Modus "manuell" -> eine Benachrichtigung, sonst nichts.
 *     Modus "automatisch" -> Download ueber den Download-Manager des Systems
 *     (laeuft unabhaengig von unserem Prozess weiter).
 *  3. [DownloadCompleteReceiver] -> [InstallWorker] spielt die Datei ueber
 *     den PackageInstaller ein. Ab Android 12 ohne Rueckfrage, wenn der User
 *     "Unbekannte Apps installieren" einmal erlaubt hat.
 *
 * Sicherheit: Android installiert ein Update nur, wenn es mit demselben
 * Schluessel signiert ist wie die installierte App und eine hoehere
 * Versionsnummer hat. Eine fremde oder aeltere APK kann so nicht
 * hineinkommen. Zusaetzlich wird die SHA-256-Pruefsumme, die GitHub zu
 * jeder Datei angibt, beim Einspielen nachgerechnet.
 */
object SelfUpdate {
    private const val LATEST_URL =
        "https://api.github.com/repos/Phydran6/Neurohelp/releases/latest"

    private const val PREFS = "neurohelp_update"
    const val MODE_AUTO = "auto"
    const val MODE_MANUAL = "manual"
    const val MODE_OFF = "off"

    private const val WORK_CHECK = "neurohelp-update-check"
    private const val WORK_CHECK_NOW = "neurohelp-update-check-now"
    const val WORK_INSTALL = "neurohelp-update-install"

    private const val CHANNEL_ID = "updates"
    private const val NOTIFY_ID = 4711

    const val STATE_IDLE = "idle"
    const val STATE_DOWNLOADING = "downloading"
    const val STATE_INSTALLING = "installing"
    const val STATE_WAITING_FOR_USER = "waitingForUser"
    const val STATE_FAILED = "failed"

    private const val PLAY_STORE = "com.android.vending"

    /** Namensteil der APK mit "Aufgaben aus anderen Apps" (release.yml). */
    private const val APP_INPUT_SUFFIX = "mit-app-eingang"

    /** Marke in den Release-Notizen, siehe release.yml. */
    private const val NOTES_END = "<!-- android-dateien -->"

    data class Release(
        val version: String,
        val notes: String,
        val apkUrl: String,
        val size: Long,
        val sha256: String?,
    )

    fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // ---------------------------------------------------------------- Status

    /**
     * Ob sich diese Installation selbst aktualisieren darf.
     *
     * Nein, wenn die Installations-Berechtigung fehlt (Play-Build) oder die
     * App aus Google Play stammt: Play signiert mit einem eigenen Schluessel,
     * die APK von GitHub passt dann nicht darueber.
     */
    fun isSupported(context: Context): Boolean =
        declaresPermission(context, Manifest.permission.REQUEST_INSTALL_PACKAGES) &&
            installerPackage(context) != PLAY_STORE

    fun installerPackage(context: Context): String? = try {
        val pm = context.packageManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            pm.getInstallSourceInfo(context.packageName).installingPackageName
        } else {
            @Suppress("DEPRECATION")
            pm.getInstallerPackageName(context.packageName)
        }
    } catch (_: Exception) {
        null
    }

    fun canInstallPackages(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            context.packageManager.canRequestPackageInstalls()

    fun mode(context: Context): String =
        prefs(context).getString("mode", MODE_MANUAL) ?: MODE_MANUAL

    fun currentVersion(context: Context): String =
        packageInfo(context).versionName ?: "0.0.0"

    fun currentVersionCode(context: Context): Long {
        val info = packageInfo(context)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
    }

    /** Der Stand fuer Flutter. */
    fun status(context: Context): Map<String, Any?> {
        val p = prefs(context)
        var state = p.getString("state", STATE_IDLE) ?: STATE_IDLE
        var progress: Double? = null

        if (state == STATE_DOWNLOADING) {
            val (done, total, status) = downloadProgress(context, p.getLong("downloadId", -1))
            if (status == null) {
                // Der Download ist beim System nicht mehr bekannt - etwa nach
                // "Speicher leeren". Dann gilt er als nicht angefangen.
                state = STATE_IDLE
                p.edit().putString("state", STATE_IDLE).apply()
            } else if (total > 0) {
                progress = done.toDouble() / total.toDouble()
            }
        }

        val available = p.getString("availableVersion", null)
        return mapOf(
            "supported" to isSupported(context),
            "mode" to mode(context),
            "current" to currentVersion(context),
            "available" to available?.takeIf { isNewer(it, currentVersion(context)) },
            "notes" to p.getString("availableNotes", null),
            "size" to p.getLong("availableSize", 0L),
            "state" to state,
            "progress" to progress,
            "error" to p.getString("error", null),
            "lastCheck" to p.getLong("lastCheck", 0L).takeIf { it > 0 },
            "canInstallPackages" to canInstallPackages(context),
        )
    }

    // -------------------------------------------------------------- Planung

    /**
     * Stellt den Modus ein und plant die regelmaessige Pruefung.
     *
     * Auch bei "manuell" wird geprueft – der User soll erfahren, dass es
     * etwas Neues gibt. Nur "aus" prueft gar nicht.
     */
    fun configure(context: Context, mode: String) {
        val clean = when (mode) {
            MODE_AUTO, MODE_MANUAL, MODE_OFF -> mode
            else -> MODE_MANUAL
        }
        prefs(context).edit().putString("mode", clean).apply()

        val work = WorkManager.getInstance(context)
        if (clean == MODE_OFF || !isSupported(context)) {
            work.cancelUniqueWork(WORK_CHECK)
            return
        }

        val request = PeriodicWorkRequestBuilder<UpdateWorker>(6, TimeUnit.HOURS)
            .setConstraints(
                Constraints.Builder()
                    .setRequiredNetworkType(NetworkType.CONNECTED)
                    .setRequiresBatteryNotLow(true)
                    .build(),
            )
            .build()
        // UPDATE statt KEEP: Bei einem Wechsel des Modus soll der Plan nicht
        // neu von vorn zaehlen, aber auch nicht doppelt laufen.
        work.enqueueUniquePeriodicWork(WORK_CHECK, ExistingPeriodicWorkPolicy.UPDATE, request)
    }

    /** Einmal sofort pruefen – beim App-Start und auf Knopfdruck. */
    fun checkSoon(context: Context) {
        if (!isSupported(context)) return
        val request = OneTimeWorkRequestBuilder<UpdateWorker>()
            .setConstraints(
                Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build(),
            )
            .setInputData(workDataOf(UpdateWorker.KEY_FOREGROUND to true))
            .build()
        WorkManager.getInstance(context)
            .enqueueUniqueWork(WORK_CHECK_NOW, ExistingWorkPolicy.REPLACE, request)
    }

    // --------------------------------------------------------------- GitHub

    /**
     * Das neueste veroeffentlichte Release, oder `null`, wenn es keins gibt.
     *
     * Es gibt zwei APKs (docs/APP-EINGANG.md). Geladen wird die, die zur
     * installierten passt - ein Update soll "Aufgaben aus anderen Apps"
     * weder still dazuholen noch still wegnehmen.
     */
    @Throws(IOException::class)
    fun fetchLatest(context: Context): Release? {
        val withAppInput = CaptureListenerService.isDeclared(context)
        val connection = (URL(LATEST_URL).openConnection() as HttpURLConnection).apply {
            connectTimeout = 15_000
            readTimeout = 20_000
            setRequestProperty("Accept", "application/vnd.github+json")
            setRequestProperty("X-GitHub-Api-Version", "2022-11-28")
            setRequestProperty("User-Agent", "Neurohelp-Android")
        }
        try {
            when (connection.responseCode) {
                HttpURLConnection.HTTP_OK -> Unit
                // Noch kein Release, das nicht als Vorabversion markiert ist.
                HttpURLConnection.HTTP_NOT_FOUND -> return null
                else -> throw IOException("GitHub antwortet mit ${connection.responseCode}")
            }
            // Eine Release-Antwort ist ein paar Kilobyte. Mehr als 1 MB ist
            // kein Release, sondern ein Fehler – nicht alles in den Speicher.
            val body = connection.inputStream.use { stream ->
                val bytes = stream.readNBytesCompat(1_048_576)
                String(bytes, Charsets.UTF_8)
            }
            return parseRelease(JSONObject(body), withAppInput)
        } finally {
            connection.disconnect()
        }
    }

    fun parseRelease(json: JSONObject, withAppInput: Boolean): Release? {
        if (json.optBoolean("draft") || json.optBoolean("prerelease")) return null
        val version = json.optString("tag_name").removePrefix("v")
        if (parseVersion(version) == null) return null

        // Namen wie in release.yml. Ohne passende APK kein Update - lieber
        // eine Version auslassen als die falsche Variante einspielen.
        val exact = if (withAppInput) {
            "Neurohelp-$version-android-$APP_INPUT_SUFFIX.apk"
        } else {
            "Neurohelp-$version-android.apk"
        }
        val assets = json.optJSONArray("assets") ?: return null
        var best: JSONObject? = null
        for (i in 0 until assets.length()) {
            val asset = assets.getJSONObject(i)
            val name = asset.optString("name")
            if (name == exact) {
                best = asset
                break
            }
            val fits = name.endsWith(".apk") && !name.contains("playstore") &&
                name.contains(APP_INPUT_SUFFIX) == withAppInput
            if (best == null && fits) {
                best = asset
            }
        }
        val asset = best ?: return null
        val url = asset.optString("browser_download_url")
        // Nur von GitHub selbst laden. Eine manipulierte Antwort koennte sonst
        // auf einen beliebigen Server zeigen.
        if (!url.startsWith("https://github.com/Phydran6/Neurohelp/releases/download/")) return null

        val digest = asset.optString("digest").takeIf { it.startsWith("sha256:") }
            ?.removePrefix("sha256:")?.lowercase()

        return Release(
            version = version,
            // Ab der Marke folgt die Anleitung fuer die Downloadseite
            // (scripts/release_notes_android.md) - in der App ueberfluessig.
            notes = json.optString("body").substringBefore(NOTES_END).trim().take(4000),
            apkUrl = url,
            size = asset.optLong("size"),
            sha256 = digest,
        )
    }

    fun remember(context: Context, release: Release?) {
        val edit = prefs(context).edit().putLong("lastCheck", System.currentTimeMillis())
        if (release == null) {
            edit.remove("availableVersion").remove("availableNotes").remove("availableSize")
                .remove("availableUrl").remove("availableSha256")
        } else {
            edit.putString("availableVersion", release.version)
                .putString("availableNotes", release.notes)
                .putLong("availableSize", release.size)
                .putString("availableUrl", release.apkUrl)
                .putString("availableSha256", release.sha256)
        }
        edit.apply()
    }

    fun rememberedRelease(context: Context): Release? {
        val p = prefs(context)
        val version = p.getString("availableVersion", null) ?: return null
        val url = p.getString("availableUrl", null) ?: return null
        return Release(
            version,
            p.getString("availableNotes", "") ?: "",
            url,
            p.getLong("availableSize", 0),
            p.getString("availableSha256", null),
        )
    }

    // ------------------------------------------------------------- Download

    /**
     * Startet den Download ueber den Download-Manager des Systems.
     *
     * Der laeuft in einem eigenen Prozess weiter, auch wenn Neurohelp
     * geschlossen oder beendet wird, und setzt nach einem Netzabbruch selbst
     * wieder an.
     *
     * [interactive]: vom User angestossen. Dann auch ueber mobile Daten und
     * mit sichtbarem Fortschritt. Im Automatik-Modus nur im WLAN und still.
     */
    fun startDownload(context: Context, release: Release, interactive: Boolean) {
        val p = prefs(context)
        // Laeuft fuer genau diese Version schon ein Download, nicht doppelt.
        if (p.getString("state", STATE_IDLE) == STATE_DOWNLOADING &&
            p.getString("downloadVersion", null) == release.version
        ) {
            val downloadId = p.getLong("downloadId", -1)
            val (_, _, status) = downloadProgress(context, downloadId)
            if (status != null && status != DownloadManager.STATUS_FAILED) {
                // Ein stilles Update wartet noch darauf, dass die App in den
                // Hintergrund geht. Tippt der User jetzt selbst, will er es
                // sofort – also nicht mehr warten.
                if (interactive) {
                    p.edit().putBoolean("interactive", true).apply()
                    if (status == DownloadManager.STATUS_SUCCESSFUL) {
                        onDownloadFinished(context, downloadId)
                    }
                }
                return
            }
        }

        val dir = context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            ?: throw IOException("Kein Speicherplatz fuer den Download verfuegbar.")
        dir.listFiles()?.filter { it.name.endsWith(".apk") }?.forEach { it.delete() }
        val fileName = "neurohelp-${release.version}.apk"

        val manager = context.getSystemService(DownloadManager::class.java)
        val request = DownloadManager.Request(Uri.parse(release.apkUrl))
            .setTitle("Neurohelp ${release.version}")
            .setDescription("Update wird geladen")
            .setMimeType("application/vnd.android.package-archive")
            .setDestinationInExternalFilesDir(context, Environment.DIRECTORY_DOWNLOADS, fileName)
            .setAllowedOverMetered(interactive)
            .setAllowedOverRoaming(false)
            .setNotificationVisibility(
                if (interactive || !declaresPermission(
                        context,
                        "android.permission.DOWNLOAD_WITHOUT_NOTIFICATION",
                    )
                ) {
                    DownloadManager.Request.VISIBILITY_VISIBLE
                } else {
                    DownloadManager.Request.VISIBILITY_HIDDEN
                },
            )
        val id = manager.enqueue(request)

        p.edit()
            .putString("state", STATE_DOWNLOADING)
            .putLong("downloadId", id)
            .putString("downloadVersion", release.version)
            .putString("downloadSha256", release.sha256)
            .putBoolean("interactive", interactive)
            .remove("error")
            .apply()
    }

    /** (geladen, gesamt, Status des Download-Managers oder null). */
    fun downloadProgress(context: Context, id: Long): Triple<Long, Long, Int?> {
        if (id < 0) return Triple(0, 0, null)
        val manager = context.getSystemService(DownloadManager::class.java)
        manager.query(DownloadManager.Query().setFilterById(id))?.use { cursor ->
            if (!cursor.moveToFirst()) return Triple(0, 0, null)
            val done = cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
            val total = cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
            val status = cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            return Triple(done, total, status)
        }
        return Triple(0, 0, null)
    }

    /** Wird vom [DownloadCompleteReceiver] aufgerufen. */
    fun onDownloadFinished(context: Context, id: Long) {
        val p = prefs(context)
        if (id != p.getLong("downloadId", -2)) return

        val (_, _, status) = downloadProgress(context, id)
        if (status != DownloadManager.STATUS_SUCCESSFUL) {
            fail(context, "Der Download hat nicht geklappt.")
            return
        }

        val request = OneTimeWorkRequestBuilder<InstallWorker>()
            .setInputData(workDataOf(InstallWorker.KEY_DOWNLOAD_ID to id))
            // Ein stilles Update wartet, solange Neurohelp offen ist
            // ([InstallWorker]). Danach wird nach 10, 20, 30 ... Minuten
            // wieder nachgesehen.
            .setBackoffCriteria(BackoffPolicy.LINEAR, 10, TimeUnit.MINUTES)
            .build()
        WorkManager.getInstance(context)
            .enqueueUniqueWork(WORK_INSTALL, ExistingWorkPolicy.REPLACE, request)
    }

    // -------------------------------------------------------- Installation

    /**
     * Spielt die geladene Datei ein.
     *
     * Die Pruefsumme wird beim Schreiben in die Installations-Sitzung
     * gerechnet, nicht vorher. Sonst koennte die Datei zwischen Pruefen und
     * Einspielen noch getauscht werden.
     */
    @Throws(IOException::class)
    fun install(context: Context, downloadId: Long) {
        val p = prefs(context)
        val manager = context.getSystemService(DownloadManager::class.java)
        val expectedSha = p.getString("downloadSha256", null)

        p.edit().putString("state", STATE_INSTALLING).apply()

        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(context.packageName)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                setInstallReason(PackageManager.INSTALL_REASON_USER)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                // Ohne Rueckfrage, wenn Android es erlaubt (eigene App,
                // "Unbekannte Apps installieren" erlaubt). Sonst fragt das
                // System nach – dann kommt der Bestaetigungsdialog.
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                setPackageSource(PackageInstaller.PACKAGE_SOURCE_DOWNLOADED_FILE)
            }
        }

        val sessionId = installer.createSession(params)
        val session = installer.openSession(sessionId)
        try {
            val digest = MessageDigest.getInstance("SHA-256")
            manager.openDownloadedFile(downloadId).use { descriptor ->
                java.io.FileInputStream(descriptor.fileDescriptor).use { input ->
                    session.openWrite("neurohelp.apk", 0, -1).use { output ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            digest.update(buffer, 0, read)
                            output.write(buffer, 0, read)
                        }
                        session.fsync(output)
                    }
                }
            }

            val actual = digest.digest().joinToString("") { "%02x".format(it) }
            if (expectedSha != null && expectedSha != actual) {
                session.abandon()
                manager.remove(downloadId)
                fail(context, "Die geladene Datei war beschaedigt. Beim naechsten Mal wird sie neu geladen.")
                return
            }

            val intent = Intent(context, InstallResultReceiver::class.java)
                .setAction(InstallResultReceiver.ACTION)
                .setPackage(context.packageName)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
            val pending = PendingIntent.getBroadcast(context, sessionId, intent, flags)
            session.commit(pending.intentSender)
        } catch (error: Exception) {
            session.abandon()
            throw if (error is IOException) error else IOException(error.message, error)
        } finally {
            session.close()
        }
    }

    fun fail(context: Context, message: String) {
        DiagnosticLog.log("FEHLER", "update", message)
        prefs(context).edit()
            .putString("state", STATE_FAILED)
            .putString("error", message)
            .apply()
    }

    fun reset(context: Context) {
        prefs(context).edit()
            .putString("state", STATE_IDLE)
            .remove("error")
            .remove("downloadId")
            .apply()
    }

    // --------------------------------------------------- Benachrichtigungen

    fun notify(context: Context, title: String, text: String, intent: PendingIntent?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        ensureChannel(context)
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setAutoCancel(true)
            .setContentIntent(intent ?: openAppIntent(context))
            .build()
        try {
            NotificationManagerCompat.from(context).notify(NOTIFY_ID, notification)
        } catch (_: SecurityException) {
            // Berechtigung inzwischen entzogen – dann eben ohne Hinweis.
        }
    }

    fun openAppIntent(context: Context): PendingIntent? {
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: return null
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        return PendingIntent.getActivity(
            context,
            0,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        // Niedrige Wichtigkeit: kein Ton, kein Aufpoppen. Ein Update ist
        // kein Grund, jemanden aus der Konzentration zu reissen.
        val channel = NotificationChannel(CHANNEL_ID, "Updates", NotificationManager.IMPORTANCE_LOW)
        channel.description = "Neue Versionen von Neurohelp"
        manager.createNotificationChannel(channel)
    }

    // --------------------------------------------------------------- Helfer

    /** Vergleicht zwei Versionen nach Semantic Versioning. */
    fun isNewer(candidate: String, current: String): Boolean {
        val a = parseVersion(candidate) ?: return false
        val b = parseVersion(current) ?: return true
        for (i in 0 until 3) {
            if (a[i] != b[i]) return a[i] > b[i]
        }
        // Gleiche Nummern: Eine fertige Version ist neuer als ihre
        // Vorabversion (0.3.0 > 0.3.0-beta.1).
        val aPre = candidate.contains('-')
        val bPre = current.contains('-')
        return !aPre && bPre
    }

    private fun parseVersion(text: String): IntArray? {
        val match = Regex("""^v?(\d+)\.(\d+)\.(\d+)""").find(text.trim()) ?: return null
        return intArrayOf(
            match.groupValues[1].toInt(),
            match.groupValues[2].toInt(),
            match.groupValues[3].toInt(),
        )
    }

    private fun packageInfo(context: Context): PackageInfo =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.packageManager.getPackageInfo(
                context.packageName,
                PackageManager.PackageInfoFlags.of(0),
            )
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(context.packageName, 0)
        }

    private fun declaresPermission(context: Context, permission: String): Boolean {
        val info = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    context.packageName,
                    PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong()),
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS)
            }
        } catch (_: Exception) {
            return false
        }
        return info.requestedPermissions?.contains(permission) == true
    }

    private fun java.io.InputStream.readNBytesCompat(limit: Int): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        var total = 0
        while (true) {
            val read = read(buffer)
            if (read < 0) break
            total += read
            if (total > limit) throw IOException("Antwort zu gross")
            out.write(buffer, 0, read)
        }
        return out.toByteArray()
    }
}
