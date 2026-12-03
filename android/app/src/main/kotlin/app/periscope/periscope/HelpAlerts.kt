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
 * Get Help's word to the person while they're in another app (as they are,
 * mostly, while being helped): a helper back and asking to see the screen
 * again (tapping opens Periscope, where Allow and Deny are), and the
 * helper's chat, answered from the notification. On a channel of their own,
 * at high importance.
 */
object HelpAlerts {
    private const val CHANNEL_ID = "help-alerts"
    private const val ASK_ID = 10
    private const val CHAT_ID = 11
    const val REPLY_KEY = "reply"

    /** Set by the activity: a reply typed in the notification. */
    var onReply: ((String) -> Unit)? = null

    /** What a reply typed after the session ended is told, in the app's words. */
    @Volatile var endedText: String = "Get Help has ended, so your reply wasn't sent."
    private var title: String = "Get Help"

    fun show(context: Context, kind: String, title: String, text: String, channel: String, reply: String) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL_ID, channel, NotificationManager.IMPORTANCE_HIGH))
        }
        val open = PendingIntent.getActivity(
            context, 2,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val chat = kind == "chat"
        if (chat) this.title = title
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_periscope)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(if (chat) NotificationCompat.CATEGORY_MESSAGE else NotificationCompat.CATEGORY_CALL)
        if (chat) {
            // Answered where it's read; mutable, as Android fills the text in.
            val answer = PendingIntent.getBroadcast(
                context, 3,
                Intent(context, HelpReplyReceiver::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0),
            )
            builder.addAction(
                NotificationCompat.Action.Builder(0, reply, answer)
                    .addRemoteInput(RemoteInput.Builder(REPLY_KEY).setLabel(reply).build())
                    .setAllowGeneratedReplies(false)
                    .build(),
            )
        }
        try {
            NotificationManagerCompat.from(context).notify(if (chat) CHAT_ID else ASK_ID, builder.build())
        } catch (e: SecurityException) {
            // Notifications not allowed: the app says so where Stop is.
        }
    }

    /** Back in the app, or the question answered: nothing left to say. */
    fun clear(context: Context) {
        val manager = NotificationManagerCompat.from(context)
        manager.cancel(ASK_ID)
        manager.cancel(CHAT_ID)
    }

    fun clearChat(context: Context) = NotificationManagerCompat.from(context).cancel(CHAT_ID)

    /** A reply that can't go (the session's over): said in its place, so
     *  it isn't taken for sent. */
    fun ended(context: Context) {
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_periscope)
            .setContentTitle(title)
            .setContentText(endedText)
            .setAutoCancel(true)
        try {
            NotificationManagerCompat.from(context).notify(CHAT_ID, builder.build())
        } catch (e: SecurityException) {
            // Notifications off: nothing to say it in.
        }
    }
}

/** A reply typed in a chat notification, passed to the help session. */
class HelpReplyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val text = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(HelpAlerts.REPLY_KEY)?.toString()?.trim()
        val reply = HelpAlerts.onReply
        // The session's over (or the app is gone): the reply can't go, and
        // that's said where it was typed.
        if (reply == null || HelpCaptureService.kept == null) {
            HelpAlerts.ended(context)
            return
        }
        if (!text.isNullOrEmpty()) reply(text)
        // Sent: the notification goes (Android shows it busy until then).
        HelpAlerts.clearChat(context)
    }
}
