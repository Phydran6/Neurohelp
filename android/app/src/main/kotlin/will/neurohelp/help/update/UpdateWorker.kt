package will.neurohelp.help.update

import android.content.Context
import android.net.ConnectivityManager
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.IOException

/**
 * Fragt GitHub nach einer neuen Version – regelmaessig im Hintergrund und
 * einmal beim App-Start.
 *
 * Laeuft auch, wenn Neurohelp geschlossen ist. Android entscheidet selbst
 * ueber den genauen Zeitpunkt (Akku, Netz); das ist Absicht, ein Update hat
 * keine Eile.
 */
class UpdateWorker(context: Context, params: WorkerParameters) :
    CoroutineWorker(context, params) {

    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        val context = applicationContext
        if (!SelfUpdate.isSupported(context)) return@withContext Result.success()

        val mode = SelfUpdate.mode(context)
        val foreground = inputData.getBoolean(KEY_FOREGROUND, false)
        if (mode == SelfUpdate.MODE_OFF && !foreground) return@withContext Result.success()

        val release = try {
            SelfUpdate.fetchLatest(context)
        } catch (_: IOException) {
            // Kein Netz, GitHub gerade nicht erreichbar, Anfrage-Limit:
            // Beim naechsten Mal klappt es. Kein Fehler, den jemand sehen muss.
            return@withContext if (runAttemptCount < 2) Result.retry() else Result.success()
        } catch (_: org.json.JSONException) {
            return@withContext Result.success()
        }

        val current = SelfUpdate.currentVersion(context)
        val newer = release?.takeIf { SelfUpdate.isNewer(it.version, current) }
        SelfUpdate.remember(context, newer)
        if (newer == null) return@withContext Result.success()

        val prefs = SelfUpdate.prefs(context)
        when (mode) {
            SelfUpdate.MODE_AUTO -> {
                // Still und nur im WLAN. Ueber mobile Daten erst, wenn der
                // User selbst auf "Jetzt aktualisieren" tippt – das kostet
                // sonst unbemerkt Datenvolumen.
                val metered = context.getSystemService(ConnectivityManager::class.java)
                    ?.isActiveNetworkMetered ?: true
                if (!metered || foreground) {
                    try {
                        SelfUpdate.startDownload(context, newer, interactive = false)
                    } catch (error: Exception) {
                        SelfUpdate.fail(context, error.message ?: "Download ließ sich nicht starten.")
                    }
                }
            }
            SelfUpdate.MODE_MANUAL -> {
                // Genau einmal je Version Bescheid geben, nicht bei jeder
                // Pruefung erneut. Ein wiederkehrender Hinweis ist Druck.
                if (!foreground && prefs.getString("notifiedVersion", null) != newer.version) {
                    SelfUpdate.notify(
                        context,
                        "Neurohelp ${newer.version} ist da",
                        "Wenn du magst, kannst du in der App aktualisieren. Keine Eile.",
                        null,
                    )
                    prefs.edit().putString("notifiedVersion", newer.version).apply()
                }
            }
        }
        Result.success()
    }

    companion object {
        /** Beim App-Start angestossen: keine Benachrichtigung, die App zeigt es selbst. */
        const val KEY_FOREGROUND = "foreground"
    }
}

/** Spielt eine fertig geladene Datei ein. */
class InstallWorker(context: Context, params: WorkerParameters) :
    CoroutineWorker(context, params) {

    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        val id = inputData.getLong(KEY_DOWNLOAD_ID, -1)
        if (id < 0) return@withContext Result.failure()

        // Android beendet die App, wenn es sie ersetzt. Ein stilles Update
        // waehrend der Benutzung sah deshalb aus wie ein Absturz: Neurohelp
        // war ploetzlich weg, ohne ein Wort. Also warten, bis die App im
        // Hintergrund liegt. Hat der User selbst auf "Jetzt aktualisieren"
        // getippt, weiss er, was kommt - dann sofort.
        val interactive = SelfUpdate.prefs(applicationContext).getBoolean("interactive", true)
        if (!interactive && AppVisibility.isVisible) return@withContext Result.retry()

        try {
            SelfUpdate.install(applicationContext, id)
            Result.success()
        } catch (error: Exception) {
            SelfUpdate.fail(
                applicationContext,
                "Das Update ließ sich nicht einspielen. (${error.message ?: error.javaClass.simpleName})",
            )
            Result.failure()
        }
    }

    companion object {
        const val KEY_DOWNLOAD_ID = "downloadId"
    }
}
