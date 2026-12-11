package app.periscope.periscope

import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Draw's board, the phone being helped's copy of the shared rules
 * (lib/features/draw/draw_logic.dart, web/src/lib/draw.js, the agent's
 * src/stage/draw.rs): the strokes shown, each fading as everyone's does.
 * Held to design/draw-cases.json by DrawBoardTest.
 */
class DrawBoard {
    enum class Tool(val width: Int) {
        LASER(60), PEN(40), HIGHLIGHTER(180), ARROW(40), BOX(40);

        val sent: String get() = name.lowercase()
        val isShape: Boolean get() = this == ARROW || this == BOX

        companion object {
            fun byName(name: Any?): Tool? = entries.firstOrNull { it.sent == name }
        }
    }

    class Point(val x: Int, val y: Int, val at: Long)

    class Stroke(val from: String, val id: Int, val tool: Tool, val color: Int, val width: Int) {
        var points: MutableList<Point> = mutableListOf()
        var end: Long? = null
    }

    val strokes: MutableList<Stroke> = mutableListOf()
    val keep: MutableMap<String, Boolean> = mutableMapOf()

    fun keeps(from: String): Boolean = keep[from] ?: false

    /** A "D" message from [from] at [now] (ms). */
    fun apply(msg: JSONObject, from: String, now: Long) {
        if (truthy(msg.opt("clear"))) {
            strokes.removeAll { it.from == from }
            return
        }
        if (msg.has("undo") && !msg.isNull("undo")) {
            val id = msg.opt("undo")
            strokes.removeAll { it.from == from && (id as? Number)?.let { n -> n.toDouble() == it.id.toDouble() } == true }
            return
        }
        val k = msg.opt("keep")
        if (k is Boolean || k == 0 || k == 1) {
            val on = truthy(k)
            keep[from] = on
            // Off: what was kept has its 4 s from now.
            if (!on) strokes.forEach { if (it.from == from && it.end != null) it.end = now }
            return
        }
        val idRaw = msg.opt("s")
        val tool = Tool.byName(msg.opt("t"))
        if (idRaw !is Int || tool == null) return
        var s = strokes.firstOrNull { it.from == from && it.id == idRaw }
        if (s == null) {
            val w = msg.opt("w")
            val width = if (w is Number && w.toDouble().isFinite()) w.toDouble().roundToInt().coerceIn(1, 1000) else tool.width
            s = Stroke(from, idRaw, tool, color(msg.opt("c")), width)
            strokes.add(s)
        }
        if (s.end != null) return
        val pts = mutableListOf<Point>()
        val p = msg.opt("p")
        if (p is JSONArray) {
            var i = 0
            while (i + 1 < p.length()) {
                val x = p.opt(i)
                val y = p.opt(i + 1)
                if (x is Number && y is Number && x.toDouble().isFinite() && y.toDouble().isFinite()) {
                    pts.add(Point(x.toDouble().roundToInt().coerceIn(0, SCALE), y.toDouble().roundToInt().coerceIn(0, SCALE), now))
                }
                i += 2
            }
        }
        if (s.tool.isShape) {
            if (pts.isNotEmpty()) s.points = mutableListOf(pts.first(), pts.last())
        } else {
            s.points.addAll(pts)
        }
        if (truthy(msg.opt("e"))) s.end = now
    }

    /** How see-through a whole stroke is now, from 1 to 0 (gone). */
    fun alpha(s: Stroke, now: Long): Double {
        val end = s.end
        if (s.tool == Tool.LASER) {
            if (end == null) return 1.0
            return max(0.0, 1 - (now - end).toDouble() / LASER_TRAIL_MS)
        }
        if (end == null || keeps(s.from)) return 1.0
        val t = now - end
        if (t < FADE_AFTER_MS) return 1.0
        return max(0.0, 1 - (t - FADE_AFTER_MS).toDouble() / FADE_MS)
    }

    /** What's left at [now]: strokes gone and a laser's faded points dropped. */
    fun prune(now: Long): List<Stroke> {
        strokes.removeAll { alpha(it, now) <= 0 }
        for (s in strokes) {
            if (s.tool != Tool.LASER) continue
            var drop = 0
            while (drop < s.points.size - 1 && pointAlpha(s, drop, now) <= 0) drop++
            if (drop > 0) s.points.subList(0, drop).clear()
        }
        return strokes
    }

    /** When the board next changes by itself (ms), or null. */
    fun nextChange(now: Long): Long? {
        var at: Long? = null
        fun take(t: Long) {
            if (at == null || t < at!!) at = t
        }
        for (s in strokes) {
            if (s.tool == Tool.LASER) {
                if (s.points.size > 1 || s.end != null) take(now)
            } else if (s.end != null && !keeps(s.from)) {
                take(max(now, s.end!! + FADE_AFTER_MS))
            }
        }
        return at
    }

    companion object {
        const val SCALE = 10000
        const val LASER_TRAIL_MS = 700L
        const val FADE_AFTER_MS = 4000L
        const val FADE_MS = 600L
        const val HIGHLIGHTER_ALPHA = 0.35
        const val ARROW_HEAD_WIDTHS = 5.0
        const val ARROW_HEAD_ANGLE = 0.5
        private const val FIRST_COLOR = 0xFFE2B451.toInt()

        /** A laser point's: its trail fades in under a second; the head stays
         *  while the laser is held. */
        fun pointAlpha(s: Stroke, index: Int, now: Long): Double {
            val head = index == s.points.size - 1
            if (head && s.end == null) return 1.0
            val since = if (head) max(s.points[index].at, s.end ?: 0) else s.points[index].at
            return (1 - (now - since).toDouble() / LASER_TRAIL_MS).coerceIn(0.0, 1.0)
        }

        /** An arrow's two head lines from its tip: (x, y, x, y) each. */
        fun arrowHead(x0: Double, y0: Double, x1: Double, y1: Double, w: Double): List<DoubleArray> {
            val len = ARROW_HEAD_WIDTHS * w
            val a = atan2(y1 - y0, x1 - x0)
            fun side(d: Double) = doubleArrayOf(x1, y1, x1 - len * cos(a + d), y1 - len * sin(a + d))
            return listOf(side(ARROW_HEAD_ANGLE), side(-ARROW_HEAD_ANGLE))
        }

        private fun truthy(v: Any?): Boolean = v == true || (v is Number && v.toDouble() != 0.0)

        /** "#rrggbb" as an opaque color; the first of the six otherwise. */
        fun color(c: Any?): Int =
            if (c is String && Regex("^#[0-9a-fA-F]{6}$").matches(c)) (0xFF000000 or c.substring(1).toLong(16)).toInt() else FIRST_COLOR
    }
}
