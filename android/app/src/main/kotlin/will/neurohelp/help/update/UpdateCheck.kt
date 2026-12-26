package will.neurohelp.help.update

import android.Manifest
import android.content.Context
import android.content.SharedPreferences
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONException
import org.json.JSONObject
import will.neurohelp.help.capture.CaptureListenerService
import will.neurohelp.help.diagnostics.DiagnosticLog
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/**
 * Nach einer neuen Version sehen und daran erinnern (docs/UPDATES.md).
 *
 * Läuft ohne Flutter: [UpdateWorker] wird von Android auch bei geschlossener
 * App gestartet. Gefragt wird GitHub einmal am Tag. Solange ein Update offen
 * ist, erinnert eine Benachrichtigung einmal am Tag daran, im Hintergrund
 * nur von 8 bis 21 Uhr. Eine neuere Version meldet sich sofort.
 *
 * Geladen und installiert wird erst, wenn der User es antippt
 * ([UpdateInstaller]).
 */
object UpdateCheck {
    private const val LATEST_URL =
        "https://api.github.com/repos/Phydran6/Neurohelp/releases/latest"
    private const val PLAY_STORE = "com.android.vending"
    private const val WORK_CHECK = "neurohelp-update-check"

    /**
     * Bis 0.8.1 gab es hier drei Modi (auto, manual, off). Heute zählt nur
     * noch, ob "off" darin steht – so gilt die alte Wahl weiter.
     */
    private const val KEY_MODE = "mode"

    private const val KEY_LAST_CHECK = "lastCheck"
    private const val KEY_LATEST = "latest"
    private const val KEY_NOTIFIED_VERSION = "notifiedVersion"
    private const val KEY_NOTIFIED_AT = "notifiedAt"

    private val lock = Any()

    fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences("neurohelp_update", Context.MODE_PRIVATE)

    // ------------------------------------------------------- Installierte App

    fun currentVersion(context: Context): String =
        packageInfo(context, 0)?.versionName ?: "0.0.0"

    fun isFromPlay(context: Context): Boolean = installer(context) == PLAY_STORE

    private fun installer(context: Context): String? = try {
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

    /**
     * Ob sich diese Installation selbst aktualisieren kann.
     *
     * Nein, wenn die Installations-Berechtigung fehlt (Play-Build) oder die
     * App aus Google Play stammt: Play signiert mit einem eigenen Schlüssel,
     * die APK von GitHub passt dann nicht darüber.
     */
    fun canSelfInstall(context: Context): Boolean =
        !isFromPlay(context) &&
            packageInfo(context, PackageManager.GET_PERMISSIONS)?.requestedPermissions
                ?.contains(Manifest.permission.REQUEST_INSTALL_PACKAGES) == true

    /** Ob "Unbekannte Apps installieren" für Neurohelp erlaubt ist. */
    fun isInstallAllowed(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            context.packageManager.canRequestPackageInstalls()

    private fun packageInfo(context: Context, flags: Int): PackageInfo? = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.packageManager.getPackageInfo(
                context.packageName,
                PackageManager.PackageInfoFlags.of(flags.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(context.packageName, flags)
        }
    } catch (_: Exception) {
        null
    }

    // ----------------------------------------------------------------- Stand

    /** Der gespeicherte Stand für Flutter, ohne Netz. */
    fun info(context: Context): Map<String, Any?> {
        val latest = cachedLatest(context)
        val apk = latest?.let { apkFor(it) }
        return mapOf(
            "version" to currentVersion(context),
            "fromPlay" to isFromPlay(context),
            "selfInstall" to canSelfInstall(context),
            "installAllowed" to isInstallAllowed(context),
            "notificationsAllowed" to UpdateNotifications.isAllowed(context),
            "lastCheck" to prefs(context).getLong(KEY_LAST_CHECK, 0L).takeIf { it > 0 },
            "newer" to (latest != null && isNewer(context, latest)),
            "latest" to latest?.let {
                mapOf(
                    "version" to it.version,
                    "notes" to it.notes,
                    "page" to it.pageUrl,
                    "published" to it.published,
                    "size" to apk?.size,
                )
            },
        )
    }

    fun apkFor(release: Release): ApkAsset? =
        UpdateRules.pickApk(release.apks, Build.SUPPORTED_ABIS.toList())

    fun isNewer(context: Context, release: Release): Boolean =
        UpdateRules.isNewer(release.version, currentVersion(context))

    fun cachedLatest(context: Context): Release? {
        val raw = prefs(context).getString(KEY_LATEST, null) ?: return null
        return try {
            Release.fromJson(JSONObject(raw))
        } catch (_: JSONException) {
            null
        }
    }

    // --------------------------------------------------------------- Prüfen

    /** Fragt GitHub jetzt. Die Meldung einer Ausnahme ist für den User. */
    @Throws(IOException::class)
    fun check(context: Context): Release? {
        val latest = try {
            fetchLatest(context)
        } catch (error: JSONException) {
            throw IOException("GitHub hat etwas Unlesbares geantwortet.", error)
        }
        prefs(context).edit()
            .putLong(KEY_LAST_CHECK, System.currentTimeMillis())
            .putString(KEY_LATEST, latest?.toJson()?.toString())
            .apply()
        return latest
    }

    /**
     * Die tägliche Prüfung. Gibt ein neueres Release zurück, wenn heute noch
     * nicht daran erinnert wurde, und erinnert dann auch gleich.
     *
     * Im Hintergrund nie nachts und nicht ohne Erlaubnis für
     * Benachrichtigungen: Sonst wäre die Erinnerung für heute verbraucht,
     * ohne dass sie jemand gesehen hat.
     */
    fun autoCheck(context: Context, background: Boolean): Release? = synchronized(lock) {
        if (!isEnabled(context) || !canSelfInstall(context)) return null
        if (background && !UpdateNotifications.isAllowed(context)) return null

        val p = prefs(context)
        val now = System.currentTimeMillis()
        val latest = if (UpdateRules.checkDue(p.getLong(KEY_LAST_CHECK, 0L), now)) {
            try {
                check(context)
            } catch (error: IOException) {
                // Kein Netz, Anfrage-Limit: Beim nächsten Mal klappt es.
                DiagnosticLog.log("INFO", "update", "Prüfung nicht möglich: ${error.message}")
                cachedLatest(context)
            }
        } else {
            cachedLatest(context)
        }

        if (latest == null || !isNewer(context, latest)) return null
        if (background && UpdateRules.isQuietTime(now)) return null
        // Läuft das Update schon, braucht es keine Erinnerung.
        if (UpdateInstaller.isBusy(context)) return null
        val due = UpdateRules.reminderDue(
            latest.version,
            now,
            p.getString(KEY_NOTIFIED_VERSION, null),
            p.getLong(KEY_NOTIFIED_AT, 0L),
        )
        if (!due) return null

        UpdateNotifications.remind(context, latest.version)
        p.edit()
            .putString(KEY_NOTIFIED_VERSION, latest.version)
            .putLong(KEY_NOTIFIED_AT, now)
            .apply()
        latest
    }

    @Throws(IOException::class, JSONException::class)
    private fun fetchLatest(context: Context): Release? {
        val connection = (URL(LATEST_URL).openConnection() as HttpURLConnection).apply {
            connectTimeout = 15_000
            readTimeout = 20_000
            setRequestProperty("Accept", "application/vnd.github+json")
            setRequestProperty("X-GitHub-Api-Version", "2022-11-28")
            setRequestProperty("User-Agent", "Neurohelp-Android")
        }
        try {
            val code = try {
                connection.responseCode
            } catch (error: IOException) {
                throw IOException("GitHub ist gerade nicht erreichbar.", error)
            }
            when (code) {
                HttpURLConnection.HTTP_OK -> Unit
                // Noch kein Release, das nicht als Vorabversion markiert ist.
                HttpURLConnection.HTTP_NOT_FOUND -> return null
                HttpURLConnection.HTTP_FORBIDDEN, 429 -> throw IOException(
                    "GitHub lässt gerade keine weiteren Anfragen zu. In einer Stunde geht es wieder.",
                )
                else -> throw IOException("GitHub antwortet mit $code.")
            }
            // Eine Release-Antwort ist ein paar Kilobyte. Mehr als 1 MB ist
            // kein Release, sondern ein Fehler – nicht alles in den Speicher.
            val body = connection.inputStream.use { it.readLimited(1_048_576) }
            return UpdateRules.parseRelease(JSONObject(body), CaptureListenerService.isDeclared(context))
        } finally {
            connection.disconnect()
        }
    }

    private fun InputStream.readLimited(limit: Int): String {
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        while (true) {
            val read = read(buffer)
            if (read < 0) break
            out.write(buffer, 0, read)
            if (out.size() > limit) throw IOException("GitHub hat etwas Unlesbares geantwortet.")
        }
        return out.toString("UTF-8")
    }

    // -------------------------------------------------------------- Planung

    fun isEnabled(context: Context): Boolean =
        prefs(context).getString(KEY_MODE, null) != "off"

    fun setEnabled(context: Context, enabled: Boolean) {
        prefs(context).edit().putString(KEY_MODE, if (enabled) "auto" else "off").apply()
        plan(context)
    }

    /**
     * Plant [UpdateWorker]. Er läuft öfter als einmal am Tag, damit die
     * Erinnerung verlässlich in die Zeit zwischen 8 und 21 Uhr fällt.
     * GitHub fragt er trotzdem nur alle 24 Stunden.
     */
    fun plan(context: Context) {
        val work = WorkManager.getInstance(context)
        if (!isEnabled(context) || !canSelfInstall(context)) {
            work.cancelUniqueWork(WORK_CHECK)
            return
        }
        val request = PeriodicWorkRequestBuilder<UpdateWorker>(3, TimeUnit.HOURS)
            .setConstraints(
                Constraints.Builder()
                    .setRequiredNetworkType(NetworkType.CONNECTED)
                    .setRequiresBatteryNotLow(true)
                    .build(),
            )
            .build()
        // UPDATE statt KEEP: Wer von einer älteren Version kommt, hat noch
        // den alten Takt im Plan.
        work.enqueueUniquePeriodicWork(WORK_CHECK, ExistingPeriodicWorkPolicy.UPDATE, request)
    }
}

/** Die tägliche Prüfung bei geschlossener App. */
class UpdateWorker(context: Context, params: WorkerParameters) :
    CoroutineWorker(context, params) {

    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        UpdateCheck.autoCheck(applicationContext, background = true)
        Result.success()
    }
}
