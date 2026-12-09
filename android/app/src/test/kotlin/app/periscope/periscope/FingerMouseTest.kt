package app.periscope.periscope

import app.periscope.periscope.FingerMouse.Action
import app.periscope.periscope.FingerMouse.Verdict
import org.junit.Assert.assertEquals
import org.junit.Test

/** Gestures as Android 13's pointer-gesture mapper and Android 14's
 *  touchpad converter send them (AOSP TouchInputMapper, GestureConverter). */
class FingerMouseTest {
    private val pad = 16
    private val screen = 3

    private fun FingerMouse.ev(
        action: Action,
        pointers: Int = 1,
        buttons: Int = 0,
        swipe: Boolean = false,
        classified: Boolean = false,
        device: Int = pad,
        down: Long = 100,
        fingerMouse: Boolean = true,
    ) = decide(action, fingerMouse, pointers, true, buttons, swipe, classified, device, down)

    @Test
    fun hoverIsAMouse() {
        val f = FingerMouse()
        assertEquals(Verdict.MOUSE, f.ev(Action.HOVER))
        assertEquals(Verdict.MOUSE, f.ev(Action.SCROLL))
        assertEquals(Verdict.PASS, f.ev(Action.OTHER))
    }

    @Test
    fun aClickIsAMouseToTheEnd() {
        val f = FingerMouse()
        assertEquals(Verdict.MOUSE, f.ev(Action.DOWN, buttons = 1))
        assertEquals(Verdict.MOUSE, f.ev(Action.MOVE, buttons = 1))
        // The button let go before the finger: still the same mouse.
        assertEquals(Verdict.MOUSE, f.ev(Action.MOVE, buttons = 0))
        assertEquals(Verdict.MOUSE, f.ev(Action.UP, buttons = 0))
        // Over: a stray move after it is left alone.
        assertEquals(Verdict.PASS, f.ev(Action.MOVE))
    }

    @Test
    fun android14TwoFingerSwipeIsAMouseWithNoButton() {
        val f = FingerMouse()
        assertEquals(Verdict.MOUSE, f.ev(Action.DOWN, swipe = true))
        assertEquals(Verdict.MOUSE, f.ev(Action.MOVE, swipe = true))
        assertEquals(Verdict.MOUSE, f.ev(Action.UP, swipe = true))
    }

    @Test
    fun android13TapWithNoButtonStaysTouch() {
        val f = FingerMouse()
        assertEquals(Verdict.PASS, f.ev(Action.DOWN))
        assertEquals(Verdict.PASS, f.ev(Action.UP))
    }

    @Test
    fun android13PinchStaysTouchAllTheWay() {
        // DOWN with one finger, then a second, moves with two, the second
        // up, then the last UP with one: none of it may turn into a mouse.
        val f = FingerMouse()
        assertEquals(Verdict.PASS, f.ev(Action.DOWN))
        assertEquals(Verdict.PASS, f.ev(Action.POINTER_DOWN, pointers = 2))
        assertEquals(Verdict.PASS, f.ev(Action.MOVE, pointers = 2))
        assertEquals(Verdict.PASS, f.ev(Action.POINTER_UP, pointers = 2))
        assertEquals(Verdict.PASS, f.ev(Action.MOVE, pointers = 1))
        assertEquals(Verdict.PASS, f.ev(Action.UP, pointers = 1))
    }

    @Test
    fun android14PinchStaysTouch() {
        val f = FingerMouse()
        assertEquals(Verdict.PASS, f.ev(Action.DOWN, classified = true))
        assertEquals(Verdict.PASS, f.ev(Action.POINTER_DOWN, pointers = 2, classified = true))
        assertEquals(Verdict.PASS, f.ev(Action.UP, classified = true))
    }

    @Test
    fun aSecondFingerInAClickCancelsItOnceAndDropsTheRest() {
        val f = FingerMouse()
        assertEquals(Verdict.MOUSE, f.ev(Action.DOWN, buttons = 1))
        assertEquals(Verdict.CANCEL_MOUSE, f.ev(Action.POINTER_DOWN, pointers = 2, buttons = 1))
        assertEquals(Verdict.DROP, f.ev(Action.MOVE, pointers = 2, buttons = 1))
        assertEquals(Verdict.DROP, f.ev(Action.POINTER_UP, pointers = 2))
        assertEquals(Verdict.DROP, f.ev(Action.UP))
        // The next gesture is decided afresh.
        assertEquals(Verdict.MOUSE, f.ev(Action.DOWN, buttons = 1, down = 200))
        assertEquals(Verdict.MOUSE, f.ev(Action.UP, down = 200))
    }

    @Test
    fun theTouchScreenMeanwhileIsLeftAlone() {
        val f = FingerMouse()
        assertEquals(Verdict.MOUSE, f.ev(Action.DOWN, buttons = 1))
        // A finger on the screen during the touchpad's click.
        assertEquals(Verdict.PASS, f.ev(Action.DOWN, device = screen, fingerMouse = false))
        assertEquals(Verdict.PASS, f.ev(Action.UP, device = screen, fingerMouse = false))
        assertEquals(Verdict.MOUSE, f.ev(Action.MOVE, buttons = 1))
        assertEquals(Verdict.MOUSE, f.ev(Action.UP))
    }

    @Test
    fun aGestureNotSeenGoingDownIsLeftAlone() {
        val f = FingerMouse()
        assertEquals(Verdict.PASS, f.ev(Action.MOVE, buttons = 1))
        assertEquals(Verdict.PASS, f.ev(Action.UP))
        assertEquals(Verdict.MOUSE, f.ev(Action.DOWN, buttons = 1))
        // Another gesture's events (an older down time) don't take its place.
        assertEquals(Verdict.PASS, f.ev(Action.MOVE, down = 50))
        assertEquals(Verdict.MOUSE, f.ev(Action.UP))
    }
}
