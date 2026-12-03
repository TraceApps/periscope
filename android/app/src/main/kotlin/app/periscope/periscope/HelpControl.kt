package app.periscope.periscope

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.ComponentName
import android.content.Context
import android.graphics.Path
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import kotlin.math.max
import kotlin.math.min

/**
 * Get Help's control: the helper's taps, swipes, scrolls, typing and the
 * phone's own buttons, carried out on this device. Android lets only an
 * accessibility service do that, which the person turns on themselves in
 * Settings. It does nothing on its own: it acts only on what a Get Help
 * session the person started passes it (MainActivity's help channel), and
 * nothing at all while there's none.
 */
class HelpControl : AccessibilityService() {
    override fun onServiceConnected() {
        instance = this
    }

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        if (instance === this) instance = null
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}

    override fun onInterrupt() {}

    /** [x], [y]: fractions of the whole screen, as it's sent. */
    private fun at(x: Double, y: Double): Pair<Float, Float> {
        val (w, h) = HelpCapture.realSize(this)
        return Pair((x.coerceIn(0.0, 1.0) * (w - 1)).toFloat(), (y.coerceIn(0.0, 1.0) * (h - 1)).toFloat())
    }

    private fun stroke(path: Path, ms: Long): Boolean {
        val g = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0, ms.coerceIn(1, 10_000)))
            .build()
        return dispatchGesture(g, null, null)
    }

    fun tap(x: Double, y: Double): Boolean {
        val (px, py) = at(x, y)
        return stroke(Path().apply { moveTo(px, py) }, 40)
    }

    fun longPress(x: Double, y: Double, ms: Int): Boolean {
        val (px, py) = at(x, y)
        return stroke(Path().apply { moveTo(px, py) }, ms.toLong())
    }

    fun swipe(xs: List<Double>, ys: List<Double>, ms: Int): Boolean {
        if (xs.isEmpty() || xs.size != ys.size) return false
        val path = Path()
        xs.indices.forEach { i ->
            val (px, py) = at(xs[i], ys[i])
            if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
        }
        return stroke(path, ms.toLong())
    }

    /** Wheel notches as a swipe: turned down, the content moves up, so the
     *  finger goes up; a notch an eighth of the screen. */
    fun scroll(x: Double, y: Double, dx: Int, dy: Int): Boolean {
        val (px, py) = at(x, y)
        val (w, h) = HelpCapture.realSize(this)
        val step = h / 8f
        val ex = (px - dx * step).coerceIn(1f, w - 2f)
        val ey = (py - dy * step).coerceIn(1f, h - 2f)
        return stroke(Path().apply { moveTo(px, py); lineTo(ex, ey) }, 250)
    }

    fun key(name: String): Boolean = when (name) {
        "back" -> performGlobalAction(GLOBAL_ACTION_BACK)
        "home" -> performGlobalAction(GLOBAL_ACTION_HOME)
        "recents" -> performGlobalAction(GLOBAL_ACTION_RECENTS)
        "notifications" -> performGlobalAction(GLOBAL_ACTION_NOTIFICATIONS)
        "quicksettings" -> performGlobalAction(GLOBAL_ACTION_QUICK_SETTINGS)
        "backspace" -> edit(unknownSecret = false) { text, start, end ->
            if (start != end) Triple(text.removeRange(start, end), start, start)
            else if (start > 0) Triple(text.removeRange(start - 1, start), start - 1, start - 1)
            else null
        }
        "enter" -> enter()
        else -> false
    }

    /** Typed at the cursor of the field with the focus. */
    fun text(typed: String): Boolean = edit(unknownSecret = true) { text, start, end ->
        Triple(text.substring(0, start) + typed + text.substring(end), start + typed.length, start + typed.length)
    }

    private fun enter(): Boolean {
        val node = focused() ?: return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val action = AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER
            if (node.actionList.any { it.id == action.id }) return node.performAction(action.id)
        }
        return text("\n")
    }

    private fun focused(): AccessibilityNodeInfo? =
        rootInActiveWindow?.findFocus(AccessibilityNodeInfo.FOCUS_INPUT)?.takeIf { it.isEditable }

    /** A password field reads back as dots, never its text: what's been
     *  typed into the one with the focus is kept here for the next key. */
    private var secretField: AccessibilityNodeInfo? = null
    private var secret = ""

    /** Changes the focused field's text: [change] gets its text and
     *  selection and gives the new text and cursor (or null for none). In a
     *  password field holding text typed before Periscope saw it,
     *  [unknownSecret] says whether to start it afresh (typing) or leave
     *  it (Backspace can't know what it would take away). */
    private fun edit(unknownSecret: Boolean, change: (String, Int, Int) -> Triple<String, Int, Int>?): Boolean {
        val node = focused() ?: return false
        val showingHint = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && node.isShowingHintText
        val shown = if (showingHint) 0 else node.text?.length ?: 0
        val text = when {
            showingHint -> ""
            !node.isPassword -> node.text?.toString() ?: ""
            node == secretField && shown == secret.length -> secret
            shown == 0 -> ""
            unknownSecret -> ""
            else -> return false
        }
        var start = node.textSelectionStart
        var end = node.textSelectionEnd
        if (start < 0 || end < 0 || start > text.length || end > text.length) {
            start = text.length
            end = text.length
        }
        val (next, cursorStart, cursorEnd) = change(text, min(start, end), max(start, end)) ?: return false
        if (node.isPassword) {
            secretField = node
            secret = next
        }
        val set = node.performAction(
            AccessibilityNodeInfo.ACTION_SET_TEXT,
            Bundle().apply { putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, next) },
        )
        node.performAction(
            AccessibilityNodeInfo.ACTION_SET_SELECTION,
            Bundle().apply {
                putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT, cursorStart)
                putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT, cursorEnd)
            },
        )
        return set
    }

    /** The session's over: what was typed into a password field is
     *  forgotten, and control turns itself off (Android 7 and later), so
     *  nothing of it stays on after help. */
    fun done() {
        secretField = null
        secret = ""
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) disableSelf()
    }

    companion object {
        @Volatile var instance: HelpControl? = null

        /** Whether the person has turned control on in Settings >
         *  Accessibility (and Android has it running). */
        fun enabled(context: Context): Boolean {
            if (instance == null) return false
            val wanted = ComponentName(context, HelpControl::class.java).flattenToString()
            val on = Settings.Secure.getString(context.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
            return on.split(':').any { it.equals(wanted, ignoreCase = true) }
        }
    }
}
