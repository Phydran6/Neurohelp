package will.neurohelp.help.update

import android.app.DownloadManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Der Download-Manager meldet: fertig (oder abgebrochen). */
class DownloadCompleteReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != DownloadManager.ACTION_DOWNLOAD_COMPLETE) return
        val id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1)
        val app = context.applicationContext
        // Prüfsumme und Übergabe dauern ein paar Sekunden – nicht auf dem
        // UI-Thread, und Android soll die App solange nicht beenden.
        val pending = goAsync()
        Thread {
            try {
                UpdateInstaller.onDownloadComplete(app, id)
            } finally {
                pending.finish()
            }
        }.start()
    }
}

/** Antwort des PackageInstallers auf eine Installation. */
class InstallResultReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION) return
        UpdateInstaller.onInstallResult(context.applicationContext, intent)
    }

    companion object {
        const val ACTION = "will.neurohelp.help.INSTALL_STATUS"
    }
}

/** Die App wurde gerade ersetzt – durch uns oder von Hand. */
class PackageReplacedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        UpdateInstaller.onReplaced(context.applicationContext)
        UpdateCheck.plan(context.applicationContext)
    }
}
