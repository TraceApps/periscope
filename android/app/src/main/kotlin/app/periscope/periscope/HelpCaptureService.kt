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
 * Holds Get Help's screen capture up (Android only lets a foreground service
 * of the mediaProjection type keep it), with the notification that says the
 * screen is being shared and a Stop that ends it at once.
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

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSharing()
            return START_NOT_STICKY
        }
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Sharing your screen"
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: ""
        val stop = intent?.getStringExtra(EXTRA_STOP) ?: "Stop"
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION else 0
        // In the foreground first: Android 14 hands out the projection only
        // to a service that already is.
        ServiceCompat.startForeground(this, NOTIFICATION_ID, build(this, title, text, stop), type)
        val code = intent?.getIntExtra(EXTRA_CODE, Activity.RESULT_CANCELED) ?: Activity.RESULT_CANCELED
        @Suppress("DEPRECATION")
        val data: Intent? = intent?.getParcelableExtra(EXTRA_DATA)
        val manager = getSystemService(MediaProjectionManager::class.java)
        val projection = data?.let { manager.getMediaProjection(code, it) }
        if (projection == null) {
            stopSharing()
            return START_NOT_STICKY
        }
        try {
            HelpCapture.start(this, projection) {
                // Stopped by the system's own control: the app is told, and
                // this goes too.
                onStopped?.invoke()
                stopSelf()
            }
        } catch (e: Exception) {
            // No encoder at this size, or no display: the session's told
            // sharing stopped, rather than the app going down.
            android.util.Log.w("PeriscopeHelp", "couldn't share the screen: $e")
            stopSharing()
            return START_NOT_STICKY
        }
        keepAwake(true)
        return START_NOT_STICKY
    }

    private fun stopSharing() {
        keepAwake(false)
        HelpCapture.stop()
        onStopped?.invoke()
        stopSelf()
    }

    override fun onDestroy() {
        keepAwake(false)
        HelpCapture.stop()
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSharing()
        super.onTaskRemoved(rootIntent)
    }

    companion object {
        private const val CHANNEL_ID = "help"
        private const val NOTIFICATION_ID = 9
        private const val ACTION_STOP = "app.periscope.HELP_STOP"
        private const val EXTRA_CODE = "code"
        private const val EXTRA_DATA = "data"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_TEXT = "text"
        private const val EXTRA_STOP = "stop"

        /** Set by the activity: the screen stopped being shared, however. */
        var onStopped: (() -> Unit)? = null

        /** Starts sharing with the person's consent ([code], [data] from the
         *  system's screen capture prompt), the notification in their words. */
        fun start(context: Context, code: Int, data: Intent, title: String, text: String, stop: String) {
            val intent = Intent(context, HelpCaptureService::class.java)
                .putExtra(EXTRA_CODE, code)
                .putExtra(EXTRA_DATA, data)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_TEXT, text)
                .putExtra(EXTRA_STOP, stop)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
            else context.startService(intent)
        }

        fun stop(context: Context) {
            HelpCapture.stop()
            context.stopService(Intent(context, HelpCaptureService::class.java))
        }

        private fun build(context: Context, title: String, text: String, stop: String): Notification {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.getNotificationChannel(CHANNEL_ID) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(CHANNEL_ID, title, NotificationManager.IMPORTANCE_LOW),
                )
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
