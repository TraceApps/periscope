package app.periscope.periscope

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/**
 * Keeps the app's process in the foreground while sessions are open, so
 * Android does not freeze or kill it the moment someone switches apps and
 * every connection with it.
 *
 * It does no work of its own: the connections live in the Flutter engine and
 * the Rust library. It only holds the process up and shows the notification
 * that says why, with a way back in and a way to disconnect everything.
 */
class SessionService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_DISCONNECT) {
            onDisconnectAll?.invoke()
            // The app stops the service once its sessions are closed; with no
            // app left to do that, stop here.
            if (onDisconnectAll == null) stopSelf()
            return START_NOT_STICKY
        }
        val notification = build(this, intent?.getStringExtra(EXTRA_TITLE),
            intent?.getStringExtra(EXTRA_TEXT), intent?.getStringExtra(EXTRA_ACTION))
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
            ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0
        ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, type)
        // Restarting after the process died would bring back a notification
        // for sessions that no longer exist.
        return START_NOT_STICKY
    }

    /** Swiping Periscope out of Recents ends it, sessions and all. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    companion object {
        private const val CHANNEL_ID = "sessions"
        private const val NOTIFICATION_ID = 7
        private const val ACTION_DISCONNECT = "app.periscope.DISCONNECT_ALL"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_TEXT = "text"
        private const val EXTRA_ACTION = "action"

        /** Set by the activity while its engine can close sessions. */
        var onDisconnectAll: (() -> Unit)? = null

        private var running = false
        private var last: Array<String>? = null

        /**
         * Posts the notification again. One posted before the user allowed
         * notifications is dropped, not held, so this runs once they do.
         */
        fun repost(context: Context) {
            val (title, text, action) = last ?: return
            if (!running) return
            context.getSystemService(NotificationManager::class.java)
                .notify(NOTIFICATION_ID, build(context, title, text, action))
        }

        /**
         * Starts the service, or updates its notification when it is
         * already running. [channelName] names the notification channel in
         * system settings.
         */
        fun show(context: Context, title: String, text: String, action: String, channelName: String) {
            ensureChannel(context, channelName)
            last = arrayOf(title, text, action)
            if (running) {
                context.getSystemService(NotificationManager::class.java)
                    .notify(NOTIFICATION_ID, build(context, title, text, action))
                return
            }
            val intent = Intent(context, SessionService::class.java)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_TEXT, text)
                .putExtra(EXTRA_ACTION, action)
            context.startForegroundService(intent)
            running = true
        }

        fun hide(context: Context) {
            if (!running) return
            running = false
            context.stopService(Intent(context, SessionService::class.java))
        }

        private fun ensureChannel(context: Context, name: String) {
            val manager = context.getSystemService(NotificationManager::class.java)
            // Low importance: no sound, no pop-up, just a quiet entry in the
            // shade for as long as sessions are open. Re-creating an existing
            // channel only renames it, which follows the app's language.
            val channel = NotificationChannel(CHANNEL_ID, name, NotificationManager.IMPORTANCE_LOW)
            channel.setShowBadge(false)
            manager.createNotificationChannel(channel)
        }

        private fun build(context: Context, title: String?, text: String?, action: String?): Notification {
            val open = PendingIntent.getActivity(
                context, 0,
                Intent(context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val disconnect = PendingIntent.getService(
                context, 1,
                Intent(context, SessionService::class.java).setAction(ACTION_DISCONNECT),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            return NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_periscope)
                .setContentTitle(title ?: "Periscope")
                .setContentText(text)
                .setContentIntent(open)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setCategory(NotificationCompat.CATEGORY_SERVICE)
                .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
                .addAction(0, action ?: "Disconnect All", disconnect)
                .build()
        }
    }
}
