package app.periscope.periscope

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/**
 * Holds Get Help up from Start to the end of the session: while nobody
 * watches, a light foreground service (specialUse) whose notification says
 * Get Help is on, with Stop, so Android doesn't freeze the app and the
 * helper's return (or a message) still reaches the phone; while a helper
 * watches, the screen capture too (Android only lets a foreground service of
 * the mediaProjection type keep it), its notification saying the screen is
 * shared, with Stop. Stop ends the session at once.
 */
class HelpCaptureService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    /** The screen kept on while it's shared: a phone that dims and locks
     *  can't be unlocked from afar, and the helper would see nothing. */
    private var awake: PowerManager.WakeLock? = null

    private fun keepAwake(on: Boolean) {
        if (on && awake == null) {
            @Suppress("DEPRECATION")
            awake = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ON_AFTER_RELEASE, "periscope:help")
                .apply { acquire(4 * 60 * 60 * 1000L) }
        } else if (!on) {
            awake?.let { if (it.isHeld) it.release() }
            awake = null
        }
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    /** The session's on, nobody's screen shared: the light notification. */
    private fun waiting() {
        val words = kept ?: return
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
            ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0
        ServiceCompat.startForeground(this, NOTIFICATION_ID, build(this, words.title, words.text, words.stop, words.channel), type)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            endSession()
            return START_NOT_STICKY
        }
        if (intent?.action == ACTION_KEEP) {
            // Started with startForegroundService: in the foreground at once,
            // whatever it finds, or Android ends the app.
            when {
                HelpCapture.running && shared != null -> shared?.let { (n, type) -> ServiceCompat.startForeground(this, NOTIFICATION_ID, n, type) }
                kept != null -> waiting()
                else -> {
                    val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0
                    ServiceCompat.startForeground(this, NOTIFICATION_ID, build(this, "Get Help", "", "Stop", "Screen Sharing (Get Help)"), type)
                    stopSelf()
                }
            }
            return START_NOT_STICKY
        }
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Sharing your screen"
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: ""
        val stop = intent?.getStringExtra(EXTRA_STOP) ?: "Stop"
        val channel = intent?.getStringExtra(EXTRA_CHANNEL) ?: "Screen Sharing (Get Help)"
        var type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION else 0
        if (kept != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
        }
        // In the foreground first: Android 14 hands out the projection only
        // to a service that already is.
        val notification = build(this, title, text, stop, channel)
        shared = Pair(notification, type)
        ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, type)
        val code = intent?.getIntExtra(EXTRA_CODE, Activity.RESULT_CANCELED) ?: Activity.RESULT_CANCELED
        @Suppress("DEPRECATION")
        val data: Intent? = intent?.getParcelableExtra(EXTRA_DATA)
        val manager = getSystemService(MediaProjectionManager::class.java)
        val projection = data?.let { manager.getMediaProjection(code, it) }
        if (projection == null) {
            endSession()
            return START_NOT_STICKY
        }
        try {
            HelpCapture.start(this, projection) {
                // Stopped by the system's own control: the session ends
                // (the app is told), and this goes too.
                endSession()
            }
        } catch (e: Exception) {
            // No encoder at this size, or no display: the session's told
            // sharing stopped, rather than the app going down.
            android.util.Log.w("PeriscopeHelp", "couldn't share the screen: $e")
            endSession()
            return START_NOT_STICKY
        }
        keepAwake(true)
        return START_NOT_STICKY
    }

    /** Nobody watching for a while: the screen stops being shared, the
     *  session goes on (its light notification back), or this goes when
     *  there's no session to keep. */
    fun unshare() {
        keepAwake(false)
        HelpCapture.stop()
        shared = null
        if (kept != null) waiting() else stopSelf()
    }

    /** Stop (the notification's, the system's own control, Periscope
     *  swiped away): the session's over. Nothing of it is left on: control
     *  turns itself off (its kept password forgotten), the pointer and the
     *  notifications go. The app is told, and ends it its side. */
    private fun endSession() {
        keepAwake(false)
        HelpCapture.stop()
        kept = null
        shared = null
        HelpControl.instance?.done()
        HelpPointer.remove()
        HelpDraw.remove()
        HelpAlerts.clear(this)
        onStopped?.invoke()
        stopSelf()
    }

    override fun onDestroy() {
        keepAwake(false)
        HelpCapture.stop()
        if (instance === this) instance = null
        super.onDestroy()
    }

    /** Periscope swiped away from Recents mid-help: the app's side may never
     *  run again, so the session in Rust is ended here (the helper is told,
     *  rather than left on a still picture), and sharing stops. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        try {
            HelpCapture.nativeHelpStop()
        } catch (e: Throwable) {
            android.util.Log.w("PeriscopeHelp", "couldn't end the session: $e")
        }
        endSession()
        super.onTaskRemoved(rootIntent)
    }

    /** The sharing notification and its type, while the screen is shared. */
    private var shared: Pair<Notification, Int>? = null

    /** The waiting notification's words, from the app, while a session is on. */
    data class Kept(val title: String, val text: String, val stop: String, val channel: String)

    companion object {
        /** Named once, in fixed words: Android keeps a channel's name for
         *  good (the first one was named after the first helper). */
        private const val CHANNEL_ID = "help-sharing"
        private const val OLD_CHANNEL_ID = "help"
        private const val NOTIFICATION_ID = 9
        private const val ACTION_STOP = "app.periscope.HELP_STOP"
        private const val ACTION_KEEP = "app.periscope.HELP_KEEP"
        private const val EXTRA_CHANNEL = "channel"
        private const val EXTRA_CODE = "code"
        private const val EXTRA_DATA = "data"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_TEXT = "text"
        private const val EXTRA_STOP = "stop"

        /** Set by the activity: the screen stopped being shared, however. */
        var onStopped: (() -> Unit)? = null

        @Volatile private var instance: HelpCaptureService? = null

        /** The session on, from Start to its end (see [Kept]). */
        @Volatile var kept: Kept? = null

        /** Get Help started: kept in the foreground until [end]. */
        fun keep(context: Context, words: Kept) {
            kept = words
            val intent = Intent(context, HelpCaptureService::class.java).setAction(ACTION_KEEP)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
            else context.startService(intent)
        }

        /** The session's over: nothing kept, nothing shared. */
        fun end(context: Context) {
            kept = null
            HelpCapture.stop()
            context.stopService(Intent(context, HelpCaptureService::class.java))
        }

        /** Starts sharing with the person's consent ([code], [data] from the
         *  system's screen capture prompt), the notification in their words. */
        fun start(context: Context, code: Int, data: Intent, title: String, text: String, stop: String, channel: String) {
            val intent = Intent(context, HelpCaptureService::class.java)
                .putExtra(EXTRA_CODE, code)
                .putExtra(EXTRA_DATA, data)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_TEXT, text)
                .putExtra(EXTRA_STOP, stop)
                .putExtra(EXTRA_CHANNEL, channel)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
            else context.startService(intent)
        }

        /** The screen stops being shared; the session, if one's kept, goes on. */
        fun stop(context: Context) {
            val running = instance
            if (running != null) {
                running.unshare()
            } else {
                HelpCapture.stop()
                if (kept == null) context.stopService(Intent(context, HelpCaptureService::class.java))
            }
        }

        private fun build(context: Context, title: String, text: String, stop: String, channel: String): Notification {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                manager.getNotificationChannel(OLD_CHANNEL_ID)?.let { manager.deleteNotificationChannel(OLD_CHANNEL_ID) }
                if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                    manager.createNotificationChannel(
                        NotificationChannel(CHANNEL_ID, channel, NotificationManager.IMPORTANCE_LOW),
                    )
                }
            }
            val open = PendingIntent.getActivity(
                context, 0,
                Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE,
            )
            val stopIntent = PendingIntent.getService(
                context, 1,
                Intent(context, HelpCaptureService::class.java).setAction(ACTION_STOP),
                PendingIntent.FLAG_IMMUTABLE,
            )
            return NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_periscope)
                .setContentTitle(title)
                .setContentText(text)
                .setOngoing(true)
                .setContentIntent(open)
                .addAction(0, stop, stopIntent)
                .setCategory(NotificationCompat.CATEGORY_SERVICE)
                .build()
        }
    }
}
