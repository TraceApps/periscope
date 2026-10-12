package app.periscope.periscope

import android.animation.ValueAnimator
import android.content.Context
import android.content.Intent
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.WindowManager

/**
 * Get Help's pointing: where the helper points (only watching, they can't
 * tap), a ring shown on the screen for a moment, which they see too. Drawn
 * by the control service when it's on, or as an overlay when the person
 * allowed Display Over Other Apps. It takes no touches: everything under
 * it works as before.
 */
object HelpPointer {
    private const val SHOWN_MS = 2500L

    private var view: Ring? = null
    private var windows: WindowManager? = null
    private val main = Handler(Looper.getMainLooper())
    private val hide = Runnable { remove() }

    /** Whether a point can be shown: the control service is on, or the
     *  app may draw over others. */
    fun possible(context: Context): Boolean = HelpControl.instance != null || Settings.canDrawOverlays(context)

    fun openSettings(context: Context) {
        context.startActivity(
            Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${context.packageName}"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }

    /** A ring at [x], [y] (fractions of the whole screen); whether it
     *  could be shown. */
    fun show(context: Context, x: Double, y: Double): Boolean {
        val service = HelpControl.instance
        val (owner, type) = when {
            service != null -> Pair<Context, Int>(service, WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY)
            Settings.canDrawOverlays(context) -> Pair(context.applicationContext, WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY)
            else -> return false
        }
        val (w, h) = HelpCapture.realSize(context)
        main.post {
            try {
                val ring = view ?: add(owner, type, w, h) ?: return@post
                ring.at(x.coerceIn(0.0, 1.0).toFloat() * w, y.coerceIn(0.0, 1.0).toFloat() * h)
                main.removeCallbacks(hide)
                main.postDelayed(hide, SHOWN_MS)
            } catch (e: Exception) {
                android.util.Log.w("PeriscopeHelp", "couldn't point: $e")
            }
        }
        return true
    }

    private fun add(owner: Context, type: Int, w: Int, h: Int): Ring? {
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
            // person's taps go through to what's beneath the ring.
            alpha = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                minOf(0.8f, owner.getSystemService(android.hardware.input.InputManager::class.java)?.maximumObscuringOpacityForTouch ?: 0.8f)
            } else {
                1f
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        val ring = Ring(owner)
        wm.addView(ring, params)
        view = ring
        windows = wm
        return ring
    }

    /** The ring gone (and when the session ends). */
    fun remove() {
        main.removeCallbacks(hide)
        val ring = view ?: return
        view = null
        try {
            windows?.removeView(ring)
        } catch (e: Exception) {
            // Gone with its service.
        }
        windows = null
    }

    /** A ring that draws in and pulses where it's put. */
    private class Ring(context: Context) : View(context) {
        private val density = context.resources.displayMetrics.density
        private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 4 * density
            color = Color.rgb(0xE2, 0xB4, 0x51)
        }
        private val halo = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = Color.argb(0x40, 0xE2, 0xB4, 0x51)
        }
        private var cx = -1f
        private var cy = -1f
        private var t = 0f
        private val animator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 900
            repeatCount = 2
            addUpdateListener {
                t = it.animatedValue as Float
                invalidate()
            }
        }

        fun at(x: Float, y: Float) {
            cx = x
            cy = y
            animator.cancel()
            animator.start()
        }

        override fun onDraw(canvas: Canvas) {
            if (cx < 0) return
            val r = (18 + 22 * t) * density
            val alpha = ((1 - t) * 255).toInt().coerceIn(60, 255)
            halo.alpha = (alpha * 0.25f).toInt()
            stroke.alpha = alpha
            canvas.drawCircle(cx, cy, r, halo)
            canvas.drawCircle(cx, cy, r, stroke)
            canvas.drawCircle(cx, cy, 5 * density, stroke)
        }
    }
}
