package will.neurohelp.help

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import will.neurohelp.help.capture.CaptureListenerService
import will.neurohelp.help.capture.CaptureStore
import will.neurohelp.help.capture.NotificationLinks
import will.neurohelp.help.diagnostics.DiagnosticLog
import will.neurohelp.help.overlay.CallOverlay
import will.neurohelp.help.update.UpdateCheck
import will.neurohelp.help.update.UpdateInstaller
import will.neurohelp.help.update.UpdateNotifications
import java.util.concurrent.Executors

// FlutterFragmentActivity statt FlutterActivity: Der BiometricPrompt von
// Android braucht eine FragmentActivity. Ohne das schlaegt die App-Sperre
// zur Laufzeit fehl (Konzept, Abschnitt 13).
//
// Dazu vier Kanaele zu nativem Code, der ohne Flutter laufen muss oder nur
// nativ geht: Selbst-Update, Anruf-Overlay, Benachrichtigungen lesen und die
// Vorschau in der App-Uebersicht.
class MainActivity : FlutterFragmentActivity() {
    private val background = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    /** Ob die App-Uebersicht den Inhalt nicht zeigen soll. */
    private var hiddenFromRecents = false

    private var updateChannel: MethodChannel? = null

    /** Eine Update-Benachrichtigung wurde angetippt; Flutter holt es ab. */
    private var openUpdateRequested = false

    /** Wartet auf die Antwort zur Berechtigung für Benachrichtigungen. */
    private var notificationResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Vor super: Haengt der Start in Flutter, ist das die letzte Zeile
        // im Protokoll, und man weiss, bis wohin es kam.
        DiagnosticLog.log("INFO", "start", "Activity wird erstellt")
        super.onCreate(savedInstanceState)
        // Nicht nach einem Neuaufbau: Dann ist es dieselbe Absicht wie vorher.
        if (savedInstanceState == null) noteUpdateIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        noteUpdateIntent(intent)
    }

    private fun noteUpdateIntent(intent: Intent?) {
        if (intent?.action != UpdateNotifications.ACTION_OPEN_UPDATE) return
        openUpdateRequested = true
        // Beim Kaltstart hört noch niemand zu. Flutter fragt dann selbst.
        updateChannel?.invokeMethod("open", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        DiagnosticLog.log("INFO", "start", "Flutter-Engine bereit")
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "neurohelp/diagnostics").setMethodCallHandler { call, result ->
            guarded(result) { handleDiagnostics(call, result) }
        }

        val update = MethodChannel(messenger, "neurohelp/update")
        update.setMethodCallHandler { call, result ->
            guarded(result) { handleUpdate(call, result) }
        }
        updateChannel = update
        UpdateInstaller.listener = { updateChannel?.invokeMethod("install", it) }

        MethodChannel(messenger, "neurohelp/call_overlay").setMethodCallHandler { call, result ->
            guarded(result) { handleOverlay(call, result) }
        }
        MethodChannel(messenger, "neurohelp/capture").setMethodCallHandler { call, result ->
            guarded(result) { handleCapture(call, result) }
        }
        MethodChannel(messenger, "neurohelp/privacy").setMethodCallHandler { call, result ->
            guarded(result) {
                if (call.method == "hideFromRecents") {
                    hideFromRecents(call.arguments == true)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        UpdateInstaller.listener = null
        updateChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onResume() {
        super.onResume()
        UpdateInstaller.onResume(this)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    override fun onPause() {
        UpdateInstaller.onPause(this)
        // Vor Android 13 gibt es keinen eigenen Schalter fuer die Uebersicht.
        // FLAG_SECURE verdeckt sie, sperrt aber auch Bildschirmfotos –
        // deshalb nur, solange die App nicht vorn ist.
        if (hiddenFromRecents && Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        super.onPause()
    }

    private fun hideFromRecents(hidden: Boolean) {
        hiddenFromRecents = hidden
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(!hidden)
        }
    }

    override fun onDestroy() {
        background.shutdown()
        super.onDestroy()
    }

    /** Ein Fehler im nativen Teil wird zur Dart-Ausnahme, nie zum Absturz. */
    private inline fun guarded(result: MethodChannel.Result, block: () -> Unit) {
        try {
            block()
        } catch (error: Exception) {
            result.error("native", error.message ?: error.javaClass.simpleName, null)
        }
    }

    /** Langsame Arbeit (Netz, Paketliste) weg vom UI-Thread. */
    private fun async(result: MethodChannel.Result, work: () -> Any?) {
        background.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (error: Exception) {
                main.post { result.error("native", error.message ?: error.javaClass.simpleName, null) }
            }
        }
    }

    private fun open(intent: Intent): Boolean = try {
        startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    // -------------------------------------------------------- Diagnostics

    private fun handleDiagnostics(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "log" -> {
                DiagnosticLog.logText(
                    call.argument<String>("level") ?: "INFO",
                    call.argument<String>("scope") ?: "app",
                    call.argument<String>("text") ?: "",
                )
                result.success(null)
            }
            "read" -> async(result) { DiagnosticLog.read() }
            "location" -> result.success(DiagnosticLog.location())
            "clear" -> async(result) {
                DiagnosticLog.clear()
                null
            }
            else -> result.notImplemented()
        }
    }

    // ------------------------------------------------------------- Update

    private fun handleUpdate(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> result.success(UpdateCheck.info(this))
            "check" -> async(result) {
                UpdateCheck.check(applicationContext)
                UpdateCheck.info(applicationContext)
            }
            // Beim Öffnen der App. Antwort: die Version, an die gerade
            // erinnert wurde, sonst null.
            "autoCheck" -> async(result) {
                UpdateCheck.autoCheck(applicationContext, background = false)?.version
            }
            "setAutoCheck" -> {
                UpdateCheck.setEnabled(applicationContext, call.arguments != false)
                result.success(null)
            }
            "start" -> {
                val release = UpdateCheck.cachedLatest(this)
                val apk = release?.let { UpdateCheck.apkFor(it) }
                if (apk == null || !UpdateCheck.canSelfInstall(this)) {
                    result.error("start", "Für dieses Gerät gibt es gerade kein Update.", null)
                } else {
                    UpdateInstaller.start(applicationContext, release.version, apk)
                    result.success(null)
                }
            }
            "progress" -> result.success(UpdateInstaller.progress(applicationContext))
            "cancel" -> {
                UpdateInstaller.cancel(applicationContext)
                result.success(null)
            }
            "takeOpenRequest" -> {
                result.success(openUpdateRequested)
                openUpdateRequested = false
            }
            "openInstallSettings" -> result.success(openInstallSettings())
            "openNotificationSettings" -> result.success(openNotificationSettings())
            "requestNotifications" -> requestNotifications(result)
            else -> result.notImplemented()
        }
    }

    private fun openInstallSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return open(
            Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            ),
        )
    }

    private fun openNotificationSettings(): Boolean {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        }
        return open(intent)
    }

    /** Fragt (ab Android 13) und antwortet erst, wenn der User entschieden hat. */
    private fun requestNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED ||
            notificationResult != null
        ) {
            result.success(null)
            return
        }
        notificationResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQUEST_NOTIFICATIONS,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_NOTIFICATIONS) return
        notificationResult?.success(null)
        notificationResult = null
    }

    // ------------------------------------------------------------ Overlay

    private fun handleOverlay(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isPermissionGranted" -> result.success(CallOverlay.canDraw(this))
            "requestPermission" -> result.success(open(CallOverlay.permissionIntent(this)))
            "show" -> {
                val points = call.argument<List<String>>("points") ?: emptyList()
                result.success(
                    CallOverlay.show(
                        this,
                        title = call.argument<String>("title") ?: "Anruf",
                        goal = call.argument<String>("goal"),
                        points = points,
                        note = call.argument<String>("note") ?: "",
                    ),
                )
            }
            "hide" -> result.success(CallOverlay.hide(this))
            "takeNote" -> {
                val note = if (CallOverlay.isShowing) CallOverlay.hide(this) else CallOverlay.lastNote
                CallOverlay.clearNote()
                result.success(note)
            }
            else -> result.notImplemented()
        }
    }

    // ------------------------------------------------------------ Capture

    private fun handleCapture(call: MethodCall, result: MethodChannel.Result) {
        val store = CaptureStore.get(this)
        when (call.method) {
            "status" -> result.success(
                mapOf(
                    // Fehlt in der Standard-APK fuer GitHub (Play Protect).
                    "available" to CaptureListenerService.isDeclared(this),
                    "enabled" to store.enabled,
                    "accessGranted" to CaptureListenerService.isAccessGranted(this),
                ),
            )
            "setEnabled" -> {
                store.enabled = call.argument<Boolean>("enabled") == true
                if (!store.enabled) {
                    store.clear()
                    NotificationLinks.clear()
                }
                result.success(null)
            }
            "openAccessSettings" -> {
                val detail = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).putExtra(
                        Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                        CaptureListenerService.component(this).flattenToString(),
                    )
                } else {
                    null
                }
                result.success(
                    (detail != null && open(detail)) ||
                        open(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)),
                )
            }
            "apps" -> async(result) { listApps(store) }
            "setMode" -> {
                val pkg = call.argument<String>("package")
                if (pkg.isNullOrBlank()) {
                    result.error("argument", "package fehlt", null)
                } else {
                    store.setMode(pkg, call.argument<String>("mode") ?: CaptureStore.MODE_OFF)
                    if (store.modeFor(pkg) == CaptureStore.MODE_OFF) NotificationLinks.forget(pkg)
                    result.success(null)
                }
            }
            "items" -> async(result) {
                // Name und aktueller Modus der App gleich mitliefern: Die App
                // entscheidet beim Abholen, ob ein Eintrag Vorschlag oder
                // gleich Aufgabe wird.
                val labels = mutableMapOf<String, String>()
                store.list().map { item ->
                    val pkg = item["package"] as String
                    item + mapOf(
                        "mode" to store.modeFor(pkg),
                        "label" to labels.getOrPut(pkg) { labelOf(pkg) },
                    )
                }
            }
            "remove" -> {
                store.remove(call.argument<List<String>>("ids") ?: emptyList())
                result.success(null)
            }
            // Zurueck in die App, aus der eine Aufgabe kam. Sichtbar ist sie
            // ueber den LAUNCHER-Eintrag in <queries>.
            "launchableLabel" -> {
                val pkg = call.argument<String>("package")
                result.success(pkg?.takeIf { launchIntent(it) != null }?.let { labelOf(it) })
            }
            // Erst die Nachricht selbst, sonst die App.
            "openSource" -> {
                val linked = call.argument<String>("id")
                    ?.let { NotificationLinks.open(this, it) } == true
                val intent = if (linked) null else call.argument<String>("package")?.let { launchIntent(it) }
                result.success(linked || (intent != null && open(intent)))
            }
            "wipe" -> {
                store.wipe()
                NotificationLinks.clear()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun launchIntent(pkg: String): Intent? =
        packageManager.getLaunchIntentForPackage(pkg)

    private fun labelOf(pkg: String): String = try {
        packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
    } catch (_: Exception) {
        pkg
    }

    /**
     * Alle Apps mit Startsymbol, dazu die, die schon Benachrichtigungen
     * geschickt haben. Die zuletzt aktiven zuerst – das sind die, um die es
     * meistens geht (Mail, WhatsApp).
     */
    private fun listApps(store: CaptureStore): List<Map<String, Any?>> {
        val pm = packageManager
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        @Suppress("DEPRECATION")
        val activities = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(launcher, PackageManager.ResolveInfoFlags.of(0))
        } else {
            pm.queryIntentActivities(launcher, 0)
        }

        val labels = mutableMapOf<String, String>()
        for (info in activities) {
            val pkg = info.activityInfo?.packageName ?: continue
            if (pkg == packageName) continue
            labels.getOrPut(pkg) { info.loadLabel(pm).toString() }
        }
        val seen = store.seen()
        for (pkg in seen.keys) {
            if (pkg == packageName || labels.containsKey(pkg)) continue
            labels[pkg] = try {
                pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
            } catch (_: Exception) {
                pkg
            }
        }
        val modes = store.modes()
        return labels.map { (pkg, label) ->
            mapOf(
                "package" to pkg,
                "label" to label,
                "mode" to (modes[pkg] ?: CaptureStore.MODE_OFF),
                "lastSeen" to seen[pkg],
            )
        }.sortedWith(
            compareByDescending<Map<String, Any?>> { (it["lastSeen"] as Long?) ?: 0L }
                .thenBy { (it["label"] as String).lowercase() },
        )
    }

    private companion object {
        const val REQUEST_NOTIFICATIONS = 7
    }
}
