package will.neurohelp.help.update

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import will.neurohelp.help.MainActivity

/** Alle Benachrichtigungen rund ums App-Update. */
object UpdateNotifications {
    /** Damit öffnet [MainActivity] gleich die Seite "App-Update". */
    const val ACTION_OPEN_UPDATE = "will.neurohelp.help.OPEN_UPDATE"

    private const val CHANNEL_REMINDER = "app_update"
    private const val CHANNEL_INSTALL = "app_update_install"

    /** Bis 0.8.1: ein gemeinsamer, stummer Kanal. */
    private const val CHANNEL_OLD = "updates"

    private const val ID_REMINDER = 4711
    private const val ID_INSTALL = 4712

    fun isAllowed(context: Context): Boolean =
        NotificationManagerCompat.from(context).areNotificationsEnabled()

    /** "Es gibt etwas Neues" – einmal am Tag, solange es offen ist. */
    fun remind(context: Context, version: String) = show(
        context,
        ID_REMINDER,
        CHANNEL_REMINDER,
        "Neurohelp $version ist da",
        "Tippen und per Knopfdruck installieren.",
        openUpdatePage(context),
    )

    /** Android will die Installation bestätigt haben, die App ist zu. */
    fun confirm(context: Context, version: String?, confirm: Intent) = show(
        context,
        ID_INSTALL,
        CHANNEL_INSTALL,
        if (version == null) "Das Update ist bereit" else "Neurohelp $version ist bereit",
        "Tippen, um das Update zu installieren.",
        PendingIntent.getActivity(context, ID_INSTALL, confirm, FLAGS),
    )

    fun failed(context: Context, message: String) = show(
        context,
        ID_INSTALL,
        CHANNEL_INSTALL,
        "Das Update hat nicht geklappt",
        message,
        openUpdatePage(context),
    )

    fun installed(context: Context, version: String) = show(
        context,
        ID_INSTALL,
        CHANNEL_INSTALL,
        "Neurohelp ist aktualisiert",
        "Version $version ist installiert – tippen zum Öffnen.",
        openApp(context),
    )

    fun cancelReminder(context: Context) =
        NotificationManagerCompat.from(context).cancel(ID_REMINDER)

    fun cancelInstall(context: Context) =
        NotificationManagerCompat.from(context).cancel(ID_INSTALL)

    private const val FLAGS = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

    private fun openUpdatePage(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .setAction(ACTION_OPEN_UPDATE)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(context, ID_REMINDER, intent, FLAGS)
    }

    private fun openApp(context: Context): PendingIntent? =
        context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?.let { PendingIntent.getActivity(context, ID_INSTALL + 1, it, FLAGS) }

    private fun show(
        context: Context,
        id: Int,
        channel: String,
        title: String,
        text: String,
        tap: PendingIntent?,
    ) {
        if (!isAllowed(context)) return
        ensureChannels(context)
        val notification = NotificationCompat.Builder(context, channel)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setAutoCancel(true)
            .setContentIntent(tap)
            .build()
        try {
            NotificationManagerCompat.from(context).notify(id, notification)
        } catch (_: SecurityException) {
            // Berechtigung inzwischen entzogen – dann eben ohne Hinweis.
        }
    }

    private fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_REMINDER, "App-Updates", NotificationManager.IMPORTANCE_DEFAULT)
                .apply { description = "Es gibt eine neue Version von Neurohelp" },
        )
        // Kommt nur, nachdem der User das Update selbst angestoßen hat.
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_INSTALL, "App-Update einspielen", NotificationManager.IMPORTANCE_HIGH)
                .apply { description = "Ein angestoßenes Update braucht dich oder ist fertig" },
        )
        manager.deleteNotificationChannel(CHANNEL_OLD)
    }
}
