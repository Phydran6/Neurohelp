package will.neurohelp.help.update

import android.app.DownloadManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build

/** Der Download-Manager meldet: fertig (oder abgebrochen). */
class DownloadCompleteReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != DownloadManager.ACTION_DOWNLOAD_COMPLETE) return
        val id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1)
        // Prueft selbst, ob es unser Download war. Andere Apps koennen diese
        // Meldung nicht faelschen, ohne die Nummer zu kennen – und selbst
        // dann spielt Android nur eine von uns signierte, neuere APK ein.
        SelfUpdate.onDownloadFinished(context, id)
    }
}

/** Antwort des PackageInstallers auf eine Installation. */
class InstallResultReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION) return
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)

        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirm == null) {
                    SelfUpdate.fail(context, "Android hat die Installation nicht angeboten.")
                    return
                }
                SelfUpdate.prefs(context).edit()
                    .putString("state", SelfUpdate.STATE_WAITING_FOR_USER).apply()
                confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

                // Ist die App gerade offen, kommt der Dialog direkt. Sonst
                // eine Benachrichtigung – aus dem Hintergrund darf Android
                // keine Fenster mehr oeffnen.
                if (AppVisibility.isVisible) {
                    try {
                        context.startActivity(confirm)
                        return
                    } catch (_: Exception) {
                        // Dann eben ueber die Benachrichtigung.
                    }
                }
                val pending = PendingIntent.getActivity(
                    context,
                    1,
                    confirm,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
                SelfUpdate.notify(
                    context,
                    "Update ist bereit",
                    "Antippen, um Neurohelp zu aktualisieren.",
                    pending,
                )
            }

            PackageInstaller.STATUS_SUCCESS -> {
                // Meistens kommt das nicht mehr an: Android beendet die App
                // beim Ersetzen. Den Rest erledigt PackageReplacedReceiver.
                SelfUpdate.reset(context)
            }

            PackageInstaller.STATUS_FAILURE_ABORTED -> {
                // Der User hat abgelehnt. Kein Fehler, keine Meldung – beim
                // naechsten Mal wird wieder gefragt.
                SelfUpdate.reset(context)
            }

            else -> {
                val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
                SelfUpdate.fail(
                    context,
                    when (status) {
                        PackageInstaller.STATUS_FAILURE_STORAGE -> "Zu wenig Speicherplatz für das Update."
                        PackageInstaller.STATUS_FAILURE_CONFLICT,
                        PackageInstaller.STATUS_FAILURE_INCOMPATIBLE,
                        -> "Das Update passt nicht zur installierten Version. Lade es einmal von Hand von GitHub."
                        else -> "Das Update hat nicht geklappt." + (message?.let { " ($it)" } ?: "")
                    },
                )
            }
        }
    }

    companion object {
        const val ACTION = "will.neurohelp.help.INSTALL_STATUS"
    }
}

/** Die App wurde gerade ersetzt – durch uns oder von Hand. */
class PackageReplacedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val prefs = SelfUpdate.prefs(context)
        val wasOurs = prefs.getString("downloadVersion", null) == SelfUpdate.currentVersion(context)
        val interactive = prefs.getBoolean("interactive", true)
        prefs.edit().remove("downloadVersion").apply()

        SelfUpdate.reset(context)
        SelfUpdate.remember(context, null)
        // Alte Datei wegraeumen, sie ist jetzt installiert.
        context.getExternalFilesDir(android.os.Environment.DIRECTORY_DOWNLOADS)
            ?.listFiles()?.filter { it.name.endsWith(".apk") }?.forEach { it.delete() }

        // Plan neu setzen – mit dem Modus, der vorher galt.
        SelfUpdate.configure(context, SelfUpdate.mode(context))

        // Still im Hintergrund aktualisiert: einmal Bescheid sagen, damit
        // sich niemand wundert, warum etwas anders aussieht.
        if (wasOurs && !interactive) {
            SelfUpdate.notify(
                context,
                "Neurohelp ist aktualisiert",
                "Jetzt auf Version ${SelfUpdate.currentVersion(context)}.",
                null,
            )
        }
    }
}

/** Ob gerade ein Fenster von Neurohelp sichtbar ist. Setzt MainActivity. */
object AppVisibility {
    @Volatile
    var isVisible: Boolean = false
}
