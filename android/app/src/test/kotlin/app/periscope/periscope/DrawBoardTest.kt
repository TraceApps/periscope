package app.periscope.periscope

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.roundToInt

/** The phone's board against the cases every side shares
 *  (design/draw-cases.json, read from the module's folder). */
class DrawBoardTest {
    private val cases = JSONObject(File("../../design/draw-cases.json").readText())

    private fun rows(key: String): List<JSONArray> = cases.getJSONArray(key).let { a -> (0 until a.length()).map { a.getJSONArray(it) } }

    private fun board(steps: JSONArray): DrawBoard {
        val b = DrawBoard()
        for (i in 0 until steps.length()) {
            val s = steps.getJSONArray(i)
            b.apply(s.getJSONObject(2), s.getString(1), s.getLong(0))
        }
        return b
    }

    @Test
    fun strokesFadeUnlessKeptAndUndoAndClear() {
        val all = rows("board")
        assertTrue(all.isNotEmpty())
        for (c in all) {
            val b = board(c.getJSONArray(0))
            val now = c.getLong(1)
            b.prune(now)
            val got = b.strokes.map { listOf(it.from, it.id, (b.alpha(it, now) * 100).roundToInt()) }
            val want = c.getJSONArray(2).let { a ->
                (0 until a.length()).map { i -> a.getJSONArray(i).let { listOf(it.getString(0), it.getInt(1), it.getInt(2)) } }
            }
            assertEquals("$c", want, got)
        }
    }

    @Test
    fun aLasersTrailFadesInUnderASecond() {
        for (c in rows("laser")) {
            val s = DrawBoard.Stroke("me", 1, DrawBoard.Tool.LASER, 0, 60)
            val times = c.getJSONArray(0)
            s.points = (0 until times.length()).map { DrawBoard.Point(0, 0, times.getLong(it)) }.toMutableList()
            s.end = if (c.isNull(1)) null else c.getLong(1)
            val now = c.getLong(2)
            val got = s.points.indices.map { (DrawBoard.pointAlpha(s, it, now) * 100).roundToInt() }
            val want = c.getJSONArray(3).let { a -> (0 until a.length()).map { a.getInt(it) } }
            assertEquals("$c", want, got)
        }
    }

    @Test
    fun whenTheBoardNextChangesByItself() {
        for (c in rows("next")) {
            val got = board(c.getJSONArray(0)).nextChange(c.getLong(1))
            if (c.isNull(2)) assertNull("$c", got) else assertEquals("$c", c.getLong(2), got)
        }
    }

    @Test
    fun anArrowsHeadPointsBackAlongIt() {
        val h = DrawBoard.arrowHead(0.0, 0.0, 100.0, 0.0, 4.0)
        assertEquals(100.0, h[0][0], 0.0)
        assertTrue(h[0][2] < 100 && h[1][2] < 100 && h[0][3] * h[1][3] < 0)
    }

    @Test
    fun colorsAreTheSentOnesElseTheFirst() {
        assertEquals(0xFF5FB4FF.toInt(), DrawBoard.color("#5fb4ff"))
        assertEquals(0xFFE2B451.toInt(), DrawBoard.color("red"))
    }
}
