package app.periscope.periscope

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RectF
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import org.json.JSONObject
import kotlin.math.max
import kotlin.math.min

/**
 * Get Help's drawing: the helper's strokes over whatever app is open, as
 * every side draws them ([DrawBoard]), with "Sam is drawing" at the top
 * for a moment after each. Shown the way [HelpPointer] is (the control
 * service's overlay, else Display Over Other Apps); it takes no touches,
 * and goes once nothing's left to show and when the session ends.
 */
object HelpDraw {
    /** How long the pill stays after the last stroke batch, then its fade. */
    private const val PILL_MS = 1500L
    private const val PILL_FADE_MS = 300L

    private var view: Strokes? = null
    private var windows: WindowManager? = null
    private val main = Handler(Looper.getMainLooper())

    /** A "D" message from the helper ([json], with "from" and "name"), and
     *  the pill's words; whether it could be shown. */
    fun show(context: Context, json: String, pill: String): Boolean {
        val service = HelpControl.instance
        val (owner, type) = when {
            service != null -> Pair<Context, Int>(service, WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY)
            Settings.canDrawOverlays(context) -> Pair(context.applicationContext, WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY)
            else -> return false
        }
        val msg = try {
            JSONObject(json)
        } catch (e: Exception) {
            return false
        }
        val from = msg.optString("from", "helper")
        val (w, h) = HelpCapture.realSize(context)
        main.post {
            try {
                val v = view ?: add(owner, type, w, h) ?: return@post
                v.take(msg, from, pill)
            } catch (e: Exception) {
                android.util.Log.w("PeriscopeHelp", "couldn't draw: $e")
            }
        }
        return true
    }

    private fun add(owner: Context, type: Int, w: Int, h: Int): Strokes? {
        val wm = owner.getSystemService(WindowManager::class.java) ?: return null
        val params = WindowManager.LayoutParams(
            w, h, type,
            WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            // Android 12 and later block touches through another app's
            // overlay that's more than this opaque: kept under it, the
            // person's taps go through to what's beneath the strokes.
            alpha = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                minOf(0.8f, owner.getSystemService(android.hardware.input.InputManager::class.java)?.maximumObscuringOpacityForTouch ?: 0.8f)
            } else {
                1f
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        val v = Strokes(owner)
        wm.addView(v, params)
        view = v
        windows = wm
        return v
    }

    /** Gone: nothing left to show, or the session ended. */
    fun remove() {
        val v = view ?: return
        view = null
        v.stop()
        try {
            windows?.removeView(v)
        } catch (e: Exception) {
            // Gone with its service.
        }
        windows = null
    }

    private fun now(): Long = SystemClock.uptimeMillis()

    /** The strokes and the pill, redrawn while something fades. */
    private class Strokes(context: Context) : View(context) {
        private val density = context.resources.displayMetrics.density
        private val board = DrawBoard()
        private var pill = ""
        private var pillAt = 0L
        private val tick = Runnable { invalidate() }
        private var stopped = false

        private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        private val pillText = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = 13 * density
            isFakeBoldText = true
            color = Color.rgb(0xEC, 0xEA, 0xE4)
        }
        private val pillBack = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(0xD6, 0x1D, 0x20, 0x25) }
        private val pillEdge = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = density
            color = Color.rgb(0x30, 0x35, 0x3D)
        }

        fun take(msg: JSONObject, from: String, words: String) {
            val t = now()
            board.apply(msg, from, t)
            if (msg.has("s")) {
                pill = words
                pillAt = t
            }
            invalidate()
        }

        fun stop() {
            stopped = true
            removeCallbacks(tick)
        }

        override fun onDraw(canvas: Canvas) {
            if (stopped) return
            val t = now()
            board.prune(t)
            val w = width.toFloat()
            val h = height.toFloat()
            for (s in board.strokes) drawStroke(canvas, s, t, w, h)
            val pillAlpha = pillAlpha(t)
            if (pillAlpha > 0 && pill.isNotEmpty()) drawPill(canvas, pillAlpha, w)
            // Again next frame while something fades; at the next change
            // otherwise; gone once nothing's left.
            val next = board.nextChange(t)
            val pillNext = if (pillAlpha > 0) t else null
            val due = listOfNotNull(next, pillNext).minOrNull()
            removeCallbacks(tick)
            when {
                due == null -> post { if (board.strokes.isEmpty() && pillAlpha(now()) <= 0 && view === this) remove() }
                due <= t -> postInvalidateOnAnimation()
                else -> postDelayed(tick, due - t)
            }
        }

        private fun pillAlpha(t: Long): Float {
            if (pillAt == 0L) return 0f
            val since = t - pillAt
            if (since < PILL_MS) return 1f
            return max(0f, 1f - (since - PILL_MS).toFloat() / PILL_FADE_MS)
        }

        /** As every side draws them: x, y over the whole screen, widths of
         *  its height. */
        private fun drawStroke(canvas: Canvas, s: DrawBoard.Stroke, t: Long, w: Float, h: Float) {
            if (s.points.isEmpty()) return
            val a = board.alpha(s, t)
            if (a <= 0) return
            val sw = max(1.5f * density, s.width.toFloat() / DrawBoard.SCALE * h)
            fun x(p: DrawBoard.Point) = p.x.toFloat() / DrawBoard.SCALE * w
            fun y(p: DrawBoard.Point) = p.y.toFloat() / DrawBoard.SCALE * h
            fun alpha(v: Double) = (v.coerceIn(0.0, 1.0) * 255).toInt()
            line.strokeWidth = sw
            line.color = s.color
            fill.color = s.color
            val pts = s.points
            when (s.tool) {
                DrawBoard.Tool.LASER -> {
                    for (i in 1 until pts.size) {
                        val pa = DrawBoard.pointAlpha(s, i, t)
                        if (pa <= 0) continue
                        line.alpha = alpha(pa)
                        canvas.drawLine(x(pts[i - 1]), y(pts[i - 1]), x(pts[i]), y(pts[i]), line)
                    }
                    val head = DrawBoard.pointAlpha(s, pts.size - 1, t)
                    if (head > 0) {
                        val last = pts.last()
                        fill.alpha = alpha(0.3 * head)
                        canvas.drawCircle(x(last), y(last), 1.6f * sw, fill)
                        fill.alpha = alpha(head)
                        canvas.drawCircle(x(last), y(last), 0.9f * sw, fill)
                    }
                }
                DrawBoard.Tool.PEN, DrawBoard.Tool.HIGHLIGHTER -> {
                    val k = if (s.tool == DrawBoard.Tool.HIGHLIGHTER) DrawBoard.HIGHLIGHTER_ALPHA else 1.0
                    if (pts.size == 1) {
                        fill.alpha = alpha(a * k)
                        canvas.drawCircle(x(pts[0]), y(pts[0]), sw / 2, fill)
                        return
                    }
                    // One path: a highlighter's overlaps aren't darker.
                    val path = Path().apply {
                        moveTo(x(pts[0]), y(pts[0]))
                        for (p in pts.drop(1)) lineTo(x(p), y(p))
                    }
                    line.alpha = alpha(a * k)
                    canvas.drawPath(path, line)
                }
                DrawBoard.Tool.ARROW -> {
                    val x0 = x(pts.first()); val y0 = y(pts.first())
                    val x1 = x(pts.last()); val y1 = y(pts.last())
                    line.alpha = alpha(a)
                    val path = Path().apply {
                        moveTo(x0, y0)
                        lineTo(x1, y1)
                        if (x0 != x1 || y0 != y1) {
                            for (hd in DrawBoard.arrowHead(x0.toDouble(), y0.toDouble(), x1.toDouble(), y1.toDouble(), sw.toDouble())) {
                                moveTo(hd[0].toFloat(), hd[1].toFloat())
                                lineTo(hd[2].toFloat(), hd[3].toFloat())
                            }
                        }
                    }
                    canvas.drawPath(path, line)
                }
                DrawBoard.Tool.BOX -> {
                    line.alpha = alpha(a)
                    val r = RectF(
                        min(x(pts.first()), x(pts.last())), min(y(pts.first()), y(pts.last())),
                        max(x(pts.first()), x(pts.last())), max(y(pts.first()), y(pts.last())),
                    )
                    canvas.drawRect(r, line)
                }
            }
        }

        /** "Sam is drawing", top center, 16 dp down. */
        private fun drawPill(canvas: Canvas, a: Float, w: Float) {
            val padX = 12 * density
            val padY = 6 * density
            val textW = pillText.measureText(pill)
            val fm = pillText.fontMetrics
            val textH = fm.descent - fm.ascent
            val top = 16 * density + statusInset()
            val r = RectF(w / 2 - textW / 2 - padX, top, w / 2 + textW / 2 + padX, top + textH + 2 * padY)
            val radius = r.height() / 2
            val ia = (a * 255).toInt()
            pillBack.alpha = (a * 0xD6).toInt()
            pillEdge.alpha = ia
            pillText.alpha = ia
            canvas.drawRoundRect(r, radius, radius, pillBack)
            canvas.drawRoundRect(r, radius, radius, pillEdge)
            canvas.drawText(pill, r.left + padX, r.top + padY - fm.ascent, pillText)
        }

        /** Below the status bar, which the window reaches under. */
        private fun statusInset(): Float {
            val insets = rootWindowInsets ?: return 0f
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                insets.getInsets(android.view.WindowInsets.Type.statusBars()).top.toFloat()
            } else {
                @Suppress("DEPRECATION")
                insets.systemWindowInsetTop.toFloat()
            }
        }
    }
}
