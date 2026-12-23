package will.neurohelp.help.capture

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * Liest Benachrichtigungen anderer Apps – nur die, die der User in Neurohelp
 * ausgewaehlt hat – und legt sie als moegliche Aufgaben ab.
 *
 * Android startet diesen Dienst selbst, sobald der User den Zugriff erlaubt
 * hat, und haelt ihn am Laufen. Neurohelp muss dafuer nicht geoeffnet sein.
 *
 * Was hier ankommt, verlaesst das Geraet nicht.
 */
class CaptureListenerService : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        try {
            handle(sbn)
        } catch (_: Exception) {
            // Eine seltsame Benachrichtigung einer fremden App darf den Dienst
            // nicht zum Absturz bringen – sonst entzieht Android ihn.
        }
    }

    /**
     * Nach einem Neustart sind die Spruenge weg. Was noch in der Leiste
     * steht, liefert sie nach. Nur die Spruenge: Eintraege neu anzulegen
     * braechte laengst Verworfenes als Vorschlag zurueck.
     */
    override fun onListenerConnected() {
        try {
            val store = CaptureStore.get(this)
            if (!store.enabled) return
            for (sbn in activeNotifications.orEmpty()) {
                try {
                    if (store.modeFor(sbn.packageName) == CaptureStore.MODE_OFF) continue
                    read(sbn)?.let { (title, text) -> link(store, sbn, title, text) }
                } catch (_: Exception) {
                    // Eine kaputte darf die uebrigen nicht aufhalten.
                }
            }
        } catch (_: Exception) {
            // Ohne Spruenge geht es trotzdem weiter: Der Knopf oeffnet die App.
        }
    }

    private fun handle(sbn: StatusBarNotification) {
        val store = CaptureStore.get(this)
        if (!store.enabled) return
        val pkg = sbn.packageName ?: return
        if (pkg == packageName || pkg == "android" || pkg == "com.android.systemui") return

        store.markSeen(pkg, sbn.postTime)
        if (store.modeFor(pkg) == CaptureStore.MODE_OFF) return

        val (title, text) = read(sbn) ?: return
        store.add(pkg, title, text, sbn.postTime)
        link(store, sbn, title, text)
    }

    private fun link(store: CaptureStore, sbn: StatusBarNotification, title: String?, text: String?) {
        val intent = sbn.notification?.contentIntent ?: return
        val id = store.idFor(sbn.packageName, title, text) ?: return
        NotificationLinks.put(id, intent)
    }

    /** Titel und Text – oder `null`, wenn es keine Aufgabe sein kann. */
    private fun read(sbn: StatusBarNotification): Pair<String?, String?>? {
        val n = sbn.notification ?: return null
        // Zusammenfassungen ("3 neue Nachrichten"), Daueranzeigen (Musik,
        // Navigation, Downloads) und Anrufe sind keine Aufgaben.
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return null
        if (n.flags and Notification.FLAG_ONGOING_EVENT != 0) return null
        if (n.flags and Notification.FLAG_FOREGROUND_SERVICE != 0) return null
        if (n.category in IGNORED_CATEGORIES) return null

        // Nachrichten-Apps (WhatsApp, Signal, Telegram …) haengen die
        // Unterhaltung an. Gebraucht wird nur die neueste Nachricht.
        val messaging = NotificationCompat.MessagingStyle
            .extractMessagingStyleFromNotification(n)
        if (messaging != null && messaging.messages.isNotEmpty()) {
            val last = messaging.messages.last()
            val sender = last.person?.name?.toString()
            val conversation = messaging.conversationTitle?.toString()
            val title = listOfNotNull(conversation, sender).distinct().joinToString(" · ")
                .ifBlank { n.extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() }
            return title to last.text?.toString()
        }

        val extras = n.extras
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()
        val text = (
            extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
                ?: extras.getCharSequence(Notification.EXTRA_TEXT)
            )?.toString()
        return title to text
    }

    companion object {
        private val IGNORED_CATEGORIES = setOf(
            Notification.CATEGORY_CALL,
            Notification.CATEGORY_TRANSPORT,
            Notification.CATEGORY_PROGRESS,
            Notification.CATEGORY_SERVICE,
            Notification.CATEGORY_SYSTEM,
            Notification.CATEGORY_NAVIGATION,
            Notification.CATEGORY_STOPWATCH,
            Notification.CATEGORY_ALARM,
        )

        fun isAccessGranted(context: Context): Boolean =
            NotificationManagerCompat.getEnabledListenerPackages(context)
                .contains(context.packageName)

        fun component(context: Context) =
            ComponentName(context, CaptureListenerService::class.java)

        /**
         * Ob dieser Build den Dienst ueberhaupt mitbringt.
         *
         * Die Standard-APK fuer GitHub kommt ohne ihn (docs/APP-EINGANG.md):
         * Play Protect sperrt sonst die Installation aus dem Browser. Die
         * Klasse ist trotzdem da, nur das Manifest kennt sie nicht.
         */
        fun isDeclared(context: Context): Boolean = try {
            val pm = context.packageManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getServiceInfo(component(context), PackageManager.ComponentInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getServiceInfo(component(context), 0)
            }
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }
    }
}
