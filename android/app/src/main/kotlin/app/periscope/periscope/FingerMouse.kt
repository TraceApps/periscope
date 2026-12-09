package app.periscope.periscope

/**
 * Which pointer events from a "mouse" whose pointer Android says is a
 * finger go to Flutter as a mouse's (MainActivity.asMouse). A keyboard
 * cover's touchpad (Samsung's Book Cover Keyboard) and some Bluetooth mice
 * come that way, and Flutter, which takes the kind from the tool type alone,
 * would take them for touch and drop their buttons.
 *
 * Decided once a gesture, at its first finger down, and kept to its end, so
 * Flutter always sees one device go down and come up (it tells devices
 * apart by pointer and tool type):
 * - a press with a button (a click, tap-to-click from Android 14) is a
 *   mouse's, buttons kept;
 * - Android 14's two-finger swipe (one finger, no button, classified) is a
 *   mouse's with no button, which Flutter makes a trackpad's pan: it
 *   scrolls;
 * - anything else stays as Android sends it: before Android 14, a tap
 *   comes with no button (as a mouse's it would be a pan, not a click) and
 *   swipes and pinches with several fingers; a pinch from Android 14 has
 *   two pointers.
 * A second finger in a gesture taken as a mouse's cancels it (once, as the
 * mouse), and the rest of it is dropped.
 *
 * Hover, the wheel and the like are single events: a mouse's when they come
 * with one finger and no gesture classification. Plain values only, so it
 * runs in a JVM test (FingerMouseTest).
 */
class FingerMouse {
    enum class Action { DOWN, MOVE, UP, CANCEL, POINTER_DOWN, POINTER_UP, HOVER, SCROLL, OTHER }

    enum class Verdict {
        /** As Android sent it. */
        PASS,

        /** As a mouse's. */
        MOUSE,

        /** As a mouse's, cancelled: a second finger arrived. */
        CANCEL_MOUSE,

        /** Not at all: the rest of a cancelled gesture. */
        DROP,
    }

    private enum class Way { TOUCH, MOUSE, DROPPED }

    private class Gesture(val downTime: Long, var way: Way)

    private val gestures = HashMap<Int, Gesture>()

    /**
     * [fingerMouse]: the event's source is a mouse and not a touch screen.
     * [pointers], [finger]: how many pointers, and whether the first is a
     * finger. [buttons]: the buttons held. [swipe]: classified as a
     * two-finger swipe; [classified]: classified as any other gesture.
     */
    fun decide(
        action: Action,
        fingerMouse: Boolean,
        pointers: Int,
        finger: Boolean,
        buttons: Int,
        swipe: Boolean,
        classified: Boolean,
        deviceId: Int,
        downTime: Long,
    ): Verdict {
        if (!fingerMouse) return Verdict.PASS
        val one = pointers == 1 && finger
        when (action) {
            Action.HOVER, Action.SCROLL ->
                return if (one && !swipe && !classified) Verdict.MOUSE else Verdict.PASS
            Action.OTHER -> return Verdict.PASS
            Action.DOWN -> {
                val mouse = one && !classified && (buttons != 0 || swipe)
                gestures[deviceId] = Gesture(downTime, if (mouse) Way.MOUSE else Way.TOUCH)
                return if (mouse) Verdict.MOUSE else Verdict.PASS
            }
            else -> {}
        }
        val g = gestures[deviceId]
        // Not one this saw go down: as Android sends it.
        if (g == null || g.downTime != downTime) return Verdict.PASS
        val ends = action == Action.UP || action == Action.CANCEL
        if (ends) gestures.remove(deviceId)
        return when (g.way) {
            Way.TOUCH -> Verdict.PASS
            Way.DROPPED -> Verdict.DROP
            Way.MOUSE -> when {
                ends && pointers <= 1 -> Verdict.MOUSE
                ends -> Verdict.CANCEL_MOUSE
                pointers > 1 || action == Action.POINTER_DOWN || action == Action.POINTER_UP -> {
                    g.way = Way.DROPPED
                    Verdict.CANCEL_MOUSE
                }
                else -> Verdict.MOUSE
            }
        }
    }
}
