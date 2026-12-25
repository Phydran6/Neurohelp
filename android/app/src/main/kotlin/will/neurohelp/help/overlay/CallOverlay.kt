package will.neurohelp.help.overlay

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * Die Anrufbegleitung auf Android (Konzept, Abschnitt 8a): ein kleines
 * Fenster ueber der Telefon-App mit Ziel, Stichpunkten und einem Notizfeld.
 *
 * Bisher gab es dafuer nur die Schnittstelle in Dart und keine Umsetzung –
 * deshalb tauchte waehrend eines Anrufs nie etwas auf.
 *
 * Bewusst ohne Vordergrund-Dienst: Ein sichtbares Overlay-Fenster haelt den
 * Prozess ohnehin am Leben (Android stuft ihn dann als "wahrnehmbar" ein),
 * und ein Dienst braeuchte eine eigene Dauer-Benachrichtigung.
 *
 * Gestaltung wie in der App: ruhig, dunkel, grosse Schrift. Das Fenster
 * laesst sich verschieben und auf eine kleine Leiste einklappen, damit es
 * die Waehltastatur nicht verdeckt.
 */
object CallOverlay {
    private var root: LinearLayout? = null
    private var params: WindowManager.LayoutParams? = null
    private var noteField: EditText? = null
    private var body: View? = null
    private var collapsed = false

    /** Notiz, die im Fenster getippt wurde. Bleibt nach dem Ausblenden lesbar. */
    @Volatile
    var lastNote: String = ""
        private set

    private val checked = mutableSetOf<Int>()

    fun canDraw(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)

    fun permissionIntent(context: Context): Intent =
        Intent(
            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
            Uri.parse("package:${context.packageName}"),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    val isShowing: Boolean get() = root != null

    /**
     * Zeigt das Fenster an, oder aktualisiert es, wenn es schon steht.
     * Liefert `false`, wenn die Berechtigung fehlt.
     */
    fun show(context: Context, title: String, goal: String?, points: List<String>, note: String): Boolean {
        if (!canDraw(context)) return false
        val app = context.applicationContext
        hide(app)
        lastNote = note
        checked.clear()
        collapsed = false

        val wm = app.getSystemService(WindowManager::class.java)
        val view = buildView(app, title, goal, points, note)
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
        val metrics = app.resources.displayMetrics
        val lp = WindowManager.LayoutParams(
            (metrics.widthPixels * 0.9).toInt(),
            ViewGroup.LayoutParams.WRAP_CONTENT,
            type,
            // Anfangs nicht fokussierbar: Tasten und Zurueck gehen an die
            // Telefon-App. Erst ein Tipp ins Notizfeld holt die Tastatur.
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = dp(app, 72)
            softInputMode = WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
        }

        return try {
            wm.addView(view, lp)
            root = view
            params = lp
            true
        } catch (_: Exception) {
            // Berechtigung gerade entzogen oder Fenster-Typ verweigert:
            // Dann bleibt es bei den Stichpunkten in der App.
            root = null
            params = null
            false
        }
    }

    /** Blendet aus und liefert die Notiz. */
    fun hide(context: Context): String {
        val view = root ?: return lastNote
        noteField?.let { lastNote = it.text.toString() }
        try {
            context.applicationContext.getSystemService(WindowManager::class.java).removeView(view)
        } catch (_: Exception) {
            // Schon weg.
        }
        root = null
        params = null
        noteField = null
        body = null
        return lastNote
    }

    fun clearNote() {
        lastNote = ""
    }

    // --------------------------------------------------------------- Aufbau

    @SuppressLint("ClickableViewAccessibility", "SetTextI18n")
    private fun buildView(
        context: Context,
        title: String,
        goal: String?,
        points: List<String>,
        note: String,
    ): LinearLayout {
        val text = Color.parseColor("#F2F4FA")
        val muted = Color.parseColor("#A9B2CC")

        val card = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(context, 16), dp(context, 10), dp(context, 16), dp(context, 14))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#F00A1331"))
                cornerRadius = dp(context, 20).toFloat()
                setStroke(dp(context, 1), Color.parseColor("#334A5A8A"))
            }
            elevation = dp(context, 8).toFloat()
        }

        // Kopfzeile: Titel, einklappen, schliessen. Zum Verschieben anfassen.
        val header = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val titleView = TextView(context).apply {
            this.text = title
            setTextColor(text)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
            typeface = Typeface.DEFAULT_BOLD
            maxLines = 1
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        val toggle = headerButton(context, "–", "Einklappen")
        val close = headerButton(context, "✕", "Ausblenden")
        header.addView(titleView)
        header.addView(toggle)
        header.addView(close)
        card.addView(header)

        val content = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, dp(context, 6), 0, 0)
        }

        if (!goal.isNullOrBlank()) {
            content.addView(
                TextView(context).apply {
                    this.text = goal
                    setTextColor(muted)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
                    setPadding(0, 0, 0, dp(context, 8))
                },
            )
        }

        // Stichpunkte: antippen hakt ab (durchgestrichen) – rein fuer den
        // Moment, ohne Zaehler und ohne Fortschrittsbalken.
        val list = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }
        points.forEachIndexed { index, point ->
            list.addView(
                TextView(context).apply {
                    this.text = "•  $point"
                    setTextColor(text)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
                    setPadding(0, dp(context, 6), 0, dp(context, 6))
                    setOnClickListener {
                        if (!checked.add(index)) checked.remove(index)
                        val done = index in checked
                        paintFlags = if (done) {
                            paintFlags or Paint.STRIKE_THRU_TEXT_FLAG
                        } else {
                            paintFlags and Paint.STRIKE_THRU_TEXT_FLAG.inv()
                        }
                        alpha = if (done) 0.5f else 1f
                    }
                },
            )
        }
        val scroll = ScrollView(context).apply {
            addView(list)
            // Hoechstens etwa die halbe Bildschirmhoehe, damit die
            // Telefon-App bedienbar bleibt.
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
        }
        content.addView(scroll)
        scroll.viewTreeObserver.addOnGlobalLayoutListener {
            val max = (context.resources.displayMetrics.heightPixels * 0.35).toInt()
            if (scroll.height > max) {
                scroll.layoutParams = scroll.layoutParams.apply { height = max }
            }
        }

        val field = EditText(context).apply {
            setText(note)
            hint = "Notiz zum Gespräch"
            setTextColor(text)
            setHintTextColor(muted)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            inputType = InputType.TYPE_CLASS_TEXT or
                InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            minLines = 1
            maxLines = 4
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#22FFFFFF"))
                cornerRadius = dp(context, 12).toFloat()
            }
            setPadding(dp(context, 12), dp(context, 10), dp(context, 12), dp(context, 10))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = dp(context, 10) }
            setOnTouchListener { v, event ->
                if (event.action == MotionEvent.ACTION_UP) setFocusable(context, true)
                if (event.action == MotionEvent.ACTION_UP) v.performClick()
                false
            }
        }
        noteField = field
        content.addView(field)
        card.addView(content)
        body = content

        toggle.setOnClickListener {
            collapsed = !collapsed
            content.visibility = if (collapsed) View.GONE else View.VISIBLE
            toggle.text = if (collapsed) "+" else "–"
            toggle.contentDescription = if (collapsed) "Aufklappen" else "Einklappen"
            if (collapsed) setFocusable(context, false)
        }
        close.setOnClickListener { hide(context) }

        // Tipp ausserhalb: Tastatur weg, Eingaben gehen wieder an die
        // Telefon-App.
        card.setOnTouchListener { _, event ->
            if (event.action == MotionEvent.ACTION_OUTSIDE) setFocusable(context, false)
            false
        }

        // Verschieben ueber die Kopfzeile.
        var startY = 0
        var touchY = 0f
        header.setOnTouchListener { _, event ->
            val lp = params ?: return@setOnTouchListener false
            when (event.action) {
                // `true` schon hier: Wer das Aufsetzen des Fingers nicht
                // annimmt, bekommt von Android die Bewegung danach nie zu
                // sehen. Die Knoepfe in der Kopfzeile stoert das nicht, sie
                // sind als eigene Views vorher dran.
                MotionEvent.ACTION_DOWN -> {
                    startY = lp.y
                    touchY = event.rawY
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    // Unten begrenzt: Das Fenster darf ueber den Rand
                    // hinaus (FLAG_LAYOUT_NO_LIMITS) und waere sonst weg.
                    val lowest = context.resources.displayMetrics.heightPixels -
                        dp(context, 96)
                    val wanted = startY + (event.rawY - touchY).toInt()
                    lp.y = wanted.coerceIn(0, lowest.coerceAtLeast(0))
                    update(context, lp)
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> true
                else -> false
            }
        }

        return card
    }

    private fun headerButton(context: Context, label: String, description: String) =
        TextView(context).apply {
            text = label
            contentDescription = description
            setTextColor(Color.parseColor("#F2F4FA"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
            gravity = Gravity.CENTER
            val size = dp(context, 44)
            layoutParams = LinearLayout.LayoutParams(size, size)
        }

    private fun setFocusable(context: Context, focusable: Boolean) {
        val lp = params ?: return
        val flag = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
        val isFocusable = lp.flags and flag == 0
        if (isFocusable == focusable) return
        lp.flags = if (focusable) lp.flags and flag.inv() else lp.flags or flag
        update(context, lp)
        val field = noteField ?: return
        val ime = context.getSystemService(InputMethodManager::class.java)
        if (focusable) {
            field.requestFocus()
            ime.showSoftInput(field, InputMethodManager.SHOW_IMPLICIT)
        } else {
            lastNote = field.text.toString()
            ime.hideSoftInputFromWindow(field.windowToken, 0)
            field.clearFocus()
        }
    }

    private fun update(context: Context, lp: WindowManager.LayoutParams) {
        val view = root ?: return
        try {
            context.applicationContext.getSystemService(WindowManager::class.java)
                .updateViewLayout(view, lp)
        } catch (_: Exception) {
            // Fenster schon entfernt.
        }
    }

    private fun dp(context: Context, value: Int): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            context.resources.displayMetrics,
        ).toInt()
}
