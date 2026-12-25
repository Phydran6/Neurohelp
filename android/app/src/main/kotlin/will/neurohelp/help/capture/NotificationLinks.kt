package will.neurohelp.help.capture

import android.app.ActivityOptions
import android.app.PendingIntent
import android.content.Context
import android.os.Build
import android.os.Bundle

/**
 * Der Sprung hinter einer Benachrichtigung – genau das, was beim Antippen
 * in der Leiste passiert waere (docs/APP-EINGANG.md).
 *
 * Nur im Arbeitsspeicher: Android laesst einen PendingIntent nicht auf die
 * Platte schreiben. Er gilt aber weiter, wenn die Benachrichtigung schon
 * weggewischt ist. Startet der Prozess neu, fuellt der Dienst mit dem auf,
 * was noch in der Leiste steht; fuer alles andere bleibt der Weg in die App.
 */
object NotificationLinks {
    private const val MAX_LINKS = 200

    /** Schluessel ist die Id aus [CaptureStore.idFor]. */
    private val links = LinkedHashMap<String, PendingIntent>()

    @Synchronized
    fun put(id: String, intent: PendingIntent) {
        // Erst raus, dann rein: So steht das Neueste hinten.
        links.remove(id)
        links[id] = intent
        while (links.size > MAX_LINKS) links.remove(links.keys.first())
    }

    @Synchronized
    fun forget(packageName: String) {
        links.values.removeAll { it.creatorPackage == packageName }
    }

    @Synchronized
    fun clear() = links.clear()

    @Synchronized
    private fun find(id: String): PendingIntent? = links[id]

    /** `false`, wenn es den Sprung nicht (mehr) gibt. */
    fun open(context: Context, id: String): Boolean {
        val intent = find(id) ?: return false
        // Fuehrt er nicht auf einen Bildschirm, saehe der Tipp folgenlos aus.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !intent.isActivity) return false
        return try {
            intent.send(context, 0, null, null, null, null, startOptions())
            true
        } catch (_: PendingIntent.CanceledException) {
            synchronized(this) { links.remove(id) }
            false
        }
    }

    /**
     * Ab Android 14 muss der Absender ausdruecklich erlauben, dass der
     * Sprung einen Bildschirm oeffnet. Sonst passiert still gar nichts.
     */
    private fun startOptions(): Bundle? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return null
        @Suppress("DEPRECATION")
        return ActivityOptions.makeBasic()
            .setPendingIntentBackgroundActivityStartMode(
                ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED,
            )
            .toBundle()
    }
}
