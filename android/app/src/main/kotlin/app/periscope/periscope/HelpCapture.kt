package app.periscope.periscope

import android.content.Context
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import android.view.Display
import android.view.Surface
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Get Help's screen: what MediaProjection mirrors of the display, encoded by
 * the device's own H.264 encoder and handed straight to the help session in
 * Rust (periscope-api's android.rs, then periscope_stream::host), which sends
 * it to the helper. Turning the phone makes a new encoder at the new size.
 *
 * Runs only between the person here allowing a helper in and the helper
 * leaving (or the person stopping it): HelpCaptureService holds it up.
 */
object HelpCapture {
    init {
        System.loadLibrary("periscope_api")
    }

    @JvmStatic external fun nativeFrame(buffer: ByteBuffer, offset: Int, size: Int, key: Boolean, width: Int, height: Int)

    @JvmStatic external fun nativeWantsKeyframe(): Boolean

    private const val TAG = "PeriscopeHelp"

    /** The longer side of what's sent: sharp text on a phone, a picture any
     *  connection carries. */
    private const val LONG_SIDE = 1600

    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var encoder: Encoder? = null
    private var thread: HandlerThread? = null
    private var handler: Handler? = null
    private var onStopped: (() -> Unit)? = null
    private var listener: DisplayManager.DisplayListener? = null
    private var appContext: Context? = null

    val running: Boolean get() = projection != null

    // start, stop and a turn's resize hold the same lock: they're on the
    // main and the capture threads.
    @Synchronized
    fun start(context: Context, projection: MediaProjection, onStopped: () -> Unit) {
        stop()
        appContext = context.applicationContext
        this.projection = projection
        this.onStopped = onStopped
        val t = HandlerThread("periscope-help-capture").also { it.start() }
        thread = t
        val h = Handler(t.looper)
        handler = h
        // Android 14 wants this before the virtual display; the system's
        // own "stop sharing" ends the session here too.
        projection.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                h.post { stopped() }
            }
        }, h)
        val (w, h2, dpi) = sizeNow(context)
        val enc = Encoder(w, h2)
        encoder = enc
        display = projection.createVirtualDisplay(
            "Periscope Help", w, h2, dpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, enc.surface, null, h,
        )
        // Turned: a new encoder at the new size, the mirror moved onto it.
        val dm = context.getSystemService(DisplayManager::class.java)
        val l = object : DisplayManager.DisplayListener {
            override fun onDisplayAdded(displayId: Int) {}
            override fun onDisplayRemoved(displayId: Int) {}
            override fun onDisplayChanged(displayId: Int) {
                if (displayId == Display.DEFAULT_DISPLAY) h.post { resizeIfTurned() }
            }
        }
        dm.registerDisplayListener(l, h)
        listener = l
    }

    /** Ends capture (the helper left, or the person here stopped it). */
    @Synchronized
    fun stop() {
        val ctx = appContext
        listener?.let { l -> ctx?.getSystemService(DisplayManager::class.java)?.unregisterDisplayListener(l) }
        listener = null
        display?.release()
        display = null
        encoder?.close()
        encoder = null
        val p = projection
        projection = null
        onStopped = null
        try {
            p?.stop()
        } catch (e: Exception) {
            Log.w(TAG, "stopping the projection: $e")
        }
        thread?.quitSafely()
        thread = null
        handler = null
    }

    /** Stopped from outside (the system's Stop sharing): the app is told. */
    private fun stopped() {
        val tell = onStopped
        stop()
        tell?.invoke()
    }

    @Synchronized
    private fun resizeIfTurned() {
        val ctx = appContext ?: return
        val enc = encoder ?: return
        val (w, h, dpi) = sizeNow(ctx)
        if (w == enc.width && h == enc.height) return
        val next = try {
            Encoder(w, h)
        } catch (e: Exception) {
            Log.w(TAG, "no encoder at ${w}x$h: $e")
            return
        }
        display?.resize(w, h, dpi)
        display?.surface = next.surface
        encoder = next
        enc.close()
    }

    /** The display's full size (bars included, as the mirror has it),
     *  scaled so the longer side is at most [LONG_SIDE], in even numbers. */
    private fun sizeNow(context: Context): Triple<Int, Int, Int> {
        val metrics = context.resources.displayMetrics
        val (rw, rh) = realSize(context)
        val scale = minOf(1.0, LONG_SIDE.toDouble() / max(rw, rh))
        fun even(v: Double) = (v.roundToInt() / 2) * 2
        return Triple(even(rw * scale), even(rh * scale), metrics.densityDpi)
    }

    /** The whole display in pixels, the bars included. */
    fun realSize(context: Context): Pair<Int, Int> {
        val wm = context.getSystemService(android.view.WindowManager::class.java)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val b = wm.maximumWindowMetrics.bounds
            Pair(b.width(), b.height())
        } else {
            val p = android.graphics.Point()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealSize(p)
            Pair(p.x, p.y)
        }
    }

    /**
     * One H.264 encoder fed by a Surface (the mirror draws into it), its
     * output read on a thread of its own and handed to Rust: each keyframe
     * with the SPS and PPS the encoder gave once at the start before it, so
     * a helper who comes in later can decode from it.
     */
    private class Encoder(val width: Int, val height: Int) {
        private val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        val surface: Surface
        @Volatile private var open = true
        private var config: ByteArray? = null
        private val reader: Thread

        init {
            val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                // About 4 Mbit/s at 1600x720, as many bits per pixel at other sizes.
                setInteger(MediaFormat.KEY_BIT_RATE, (width * height * 3.5).toInt().coerceIn(1_000_000, 8_000_000))
                setInteger(MediaFormat.KEY_FRAME_RATE, 30)
                // Keyframes when a helper needs one (nativeWantsKeyframe),
                // otherwise rarely.
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 10)
                // A still screen draws nothing: the last picture again, so
                // a lost packet is mended and the helper sees it's live.
                setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 250_000L)
                setInteger(MediaFormat.KEY_PRIORITY, 0)
                setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline)
            }
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            surface = codec.createInputSurface()
            codec.start()
            reader = Thread({ read() }, "periscope-help-encoder").also { it.start() }
        }

        private fun read() {
            val info = MediaCodec.BufferInfo()
            while (open) {
                if (nativeWantsKeyframe()) {
                    try {
                        codec.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) })
                    } catch (_: IllegalStateException) {
                        return
                    }
                }
                val index = try {
                    codec.dequeueOutputBuffer(info, 20_000)
                } catch (_: IllegalStateException) {
                    return
                }
                if (index < 0) continue
                val buffer = try {
                    codec.getOutputBuffer(index)
                } catch (_: IllegalStateException) {
                    return
                }
                if (buffer != null && info.size > 0) {
                    if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) {
                        config = ByteArray(info.size).also {
                            buffer.position(info.offset)
                            buffer.get(it)
                        }
                    } else if (info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0) {
                        val csd = config ?: ByteArray(0)
                        val joined = ByteBuffer.allocateDirect(csd.size + info.size)
                        joined.put(csd)
                        buffer.limit(info.offset + info.size)
                        buffer.position(info.offset)
                        joined.put(buffer)
                        nativeFrame(joined, 0, joined.capacity(), true, width, height)
                    } else {
                        nativeFrame(buffer, info.offset, info.size, false, width, height)
                    }
                }
                try {
                    codec.releaseOutputBuffer(index, false)
                } catch (_: IllegalStateException) {
                    return
                }
            }
        }

        fun close() {
            open = false
            try {
                reader.join(500)
            } catch (_: InterruptedException) {
            }
            try {
                codec.stop()
            } catch (_: Exception) {
            }
            codec.release()
            surface.release()
        }
    }
}
