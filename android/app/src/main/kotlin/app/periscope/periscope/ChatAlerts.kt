package app.periscope.periscope

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.RemoteInput

/**
 * A session's chat while Periscope is in the background: whoever's at the
 * computer wrote, said in a notification with a reply box (lib/core/platform/
 * chat_alerts.dart). One per session ([key], the saved computer), replaced
 * as more come, saying how many.
 */
object ChatAlerts {
    private const val CHANNEL_ID = "session-chat"
    const val REPLY_KEY = "reply"
    const val SESSION_KEY = "session"
    const val OPEN_KEY = "app.periscope.chat"

    /** Set by the activity: a reply typed in the notification, for [key]'s session. */
    var onReply: ((String, String) -> Unit)? = null

    private val shown = mutableSetOf<Int>()

    private fun idFor(key: String) = 2000 + (key.hashCode() and 0xffff)

    fun show(context: Context, key: String, title: String, text: String, unread: Int, channel: String, reply: String, summary: String) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL_ID, channel, NotificationManager.IMPORTANCE_HIGH))
        }
        val id = idFor(key)
        val open = PendingIntent.getActivity(
            context, id,
            // Opens that session's chat (MainActivity.onNewIntent).
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP).putExtra(OPEN_KEY, key),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        // Answered where it's read; mutable, as Android fills the text in.
        val answer = PendingIntent.getBroadcast(
            context, id,
            Intent(context, ChatReplyReceiver::class.java).putExtra(SESSION_KEY, key),
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0),
        )
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_periscope)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setOnlyAlertOnce(false)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .addAction(
                NotificationCompat.Action.Builder(0, reply, answer)
                    .addRemoteInput(RemoteInput.Builder(REPLY_KEY).setLabel(reply).build())
                    .setAllowGeneratedReplies(false)
                    .build(),
            )
        if (unread > 1) builder.setSubText(summary).setNumber(unread)
        try {
            NotificationManagerCompat.from(context).notify(id, builder.build())
            shown.add(id)
        } catch (e: SecurityException) {
            // Notifications not allowed: the chat waits in the app.
        }
    }

    /** Back in the app with chat open: nothing left to say. */
    fun clear(context: Context) {
        val manager = NotificationManagerCompat.from(context)
        shown.forEach { manager.cancel(it) }
        shown.clear()
    }

    fun clearOne(context: Context, key: String) {
        val id = idFor(key)
        NotificationManagerCompat.from(context).cancel(id)
        shown.remove(id)
    }
}

/** A reply typed in a session's chat notification, passed to that session. */
class ChatReplyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val text = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(ChatAlerts.REPLY_KEY)?.toString()?.trim()
        val key = intent.getStringExtra(ChatAlerts.SESSION_KEY) ?: return
        if (!text.isNullOrEmpty()) ChatAlerts.onReply?.invoke(key, text)
        // Sent: the notification goes (Android shows it busy until then).
        ChatAlerts.clearOne(context, key)
    }
}
