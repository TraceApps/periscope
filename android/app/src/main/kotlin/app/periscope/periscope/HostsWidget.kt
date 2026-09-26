package app.periscope.periscope

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.text.format.DateUtils
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import android.widget.Toast
import org.json.JSONArray
import org.json.JSONObject
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * The home screen widget: saved hosts with whether each is up, a tap to
 * connect and a bolt to wake. The app hands over the hosts and its own
 * (translated) words, and its latest reachability check; the widget checks
 * again itself on a timer or from its refresh button, since it runs without
 * Flutter.
 */
class HostsWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, views(context, id))
        // The system's half-hourly update: worth a fresh look.
        if (WidgetData.checkedAgo(context) > 10 * 60 * 1000) refreshInBackground(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) refreshInBackground(context)
    }

    private fun refreshInBackground(context: Context) {
        val pending = goAsync()
        WidgetData.setChecking(context, true)
        updateAll(context)
        Thread {
            try {
                WidgetData.probe(context)
            } finally {
                WidgetData.setChecking(context, false)
                updateAll(context)
                pending.finish()
            }
        }.start()
    }

    companion object {
        const val ACTION_REFRESH = "app.periscope.widget.REFRESH"

        /** Redraws every copy of the widget with the latest data. */
        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, HostsWidget::class.java))
            if (ids.isEmpty()) return
            for (id in ids) manager.updateAppWidget(id, views(context, id))
            @Suppress("DEPRECATION")
            manager.notifyAppWidgetViewDataChanged(ids, R.id.widget_list)
        }

        private fun views(context: Context, widgetId: Int): RemoteViews {
            val labels = WidgetData.labels(context)
            val views = RemoteViews(context.packageName, R.layout.widget_hosts)
            labels.optString("title").takeIf { it.isNotEmpty() }?.let {
                views.setTextViewText(R.id.widget_title, it)
            }
            labels.optString("empty").takeIf { it.isNotEmpty() }?.let {
                views.setTextViewText(R.id.widget_empty, it)
            }
            views.setTextViewText(
                R.id.widget_checked,
                if (WidgetData.isChecking(context)) "…" else WidgetData.checkedLabel(context),
            )
            labels.optString("refresh").takeIf { it.isNotEmpty() }?.let {
                views.setContentDescription(R.id.widget_refresh, it)
            }

            // The rows come from HostsWidgetService; the data URI keeps each
            // widget's adapter its own.
            val service = Intent(context, HostsWidgetService::class.java)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
            service.data = Uri.parse(service.toUri(Intent.URI_INTENT_SCHEME))
            @Suppress("DEPRECATION")
            views.setRemoteAdapter(R.id.widget_list, service)
            views.setEmptyView(R.id.widget_list, R.id.widget_empty)

            // One template for every row; each fills in its host and action.
            val template = Intent(context, WidgetActionActivity::class.java)
            views.setPendingIntentTemplate(
                R.id.widget_list,
                PendingIntent.getActivity(
                    context,
                    widgetId,
                    template,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
                ),
            )
            views.setOnClickPendingIntent(
                R.id.widget_refresh,
                PendingIntent.getBroadcast(
                    context,
                    0,
                    Intent(context, HostsWidget::class.java).setAction(ACTION_REFRESH),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            views.setOnClickPendingIntent(
                R.id.widget_logo,
                PendingIntent.getActivity(
                    context,
                    1,
                    Intent(context, MainActivity::class.java),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            return views
        }
    }
}

/** A host as the widget shows it. */
data class WidgetHost(
    val id: String,
    val label: String,
    val subtitle: String,
    val address: String,
    val port: Int,
    val mac: String?,
    val relay: Boolean,
    val tunneled: Boolean,
)

/** What the app handed over, and what the widget found out since. */
object WidgetData {
    private const val PREFS = "periscope"

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Saves what the app sent (hosts, words, statuses) and redraws. */
    fun save(context: Context, values: Map<*, *>?) {
        val edit = prefs(context).edit()
        (values?.get("hosts") as? List<*>)?.let { hosts ->
            edit.putString("widget.hosts", JSONArray(hosts.map { JSONObject(it as Map<*, *>) }).toString())
        }
        (values?.get("labels") as? Map<*, *>)?.let {
            edit.putString("widget.labels", JSONObject(it).toString())
        }
        (values?.get("status") as? Map<*, *>)?.let {
            edit.putString("widget.status", JSONObject(it).toString())
            edit.putLong("widget.checked", System.currentTimeMillis())
        }
        edit.apply()
        HostsWidget.updateAll(context)
    }

    fun hosts(context: Context): List<WidgetHost> {
        val raw = prefs(context).getString("widget.hosts", null) ?: return emptyList()
        val array = try { JSONArray(raw) } catch (e: Exception) { return emptyList() }
        return (0 until array.length()).mapNotNull { i ->
            val o = array.optJSONObject(i) ?: return@mapNotNull null
            WidgetHost(
                id = o.optString("id"),
                label = o.optString("label"),
                subtitle = o.optString("subtitle"),
                address = o.optString("address"),
                port = o.optInt("port"),
                mac = o.optString("mac").takeIf { it.isNotEmpty() },
                relay = o.optBoolean("relay"),
                tunneled = o.optBoolean("tunneled"),
            )
        }
    }

    fun labels(context: Context): JSONObject =
        try { JSONObject(prefs(context).getString("widget.labels", "{}") ?: "{}") } catch (e: Exception) { JSONObject() }

    /** "online", "asleep" or "offline", or null when not known. */
    fun status(context: Context, id: String): String? =
        try {
            JSONObject(prefs(context).getString("widget.status", "{}") ?: "{}").optString(id).takeIf { it.isNotEmpty() }
        } catch (e: Exception) { null }

    fun checkedAgo(context: Context): Long =
        System.currentTimeMillis() - prefs(context).getLong("widget.checked", 0)

    /** Says [text] in the header for a minute, in place of when it checked. */
    fun note(context: Context, text: String) {
        prefs(context).edit()
            .putString("widget.note", text)
            .putLong("widget.noteAt", System.currentTimeMillis())
            .apply()
        HostsWidget.updateAll(context)
    }

    fun checkedLabel(context: Context): String {
        val p = prefs(context)
        val note = p.getString("widget.note", null)
        if (note != null && System.currentTimeMillis() - p.getLong("widget.noteAt", 0) < 60_000) {
            return note
        }
        val at = prefs(context).getLong("widget.checked", 0)
        if (at == 0L) return ""
        return DateUtils.getRelativeTimeSpanString(
            at,
            System.currentTimeMillis(),
            DateUtils.MINUTE_IN_MILLIS,
            DateUtils.FORMAT_ABBREV_RELATIVE,
        ).toString()
    }

    fun isChecking(context: Context) = prefs(context).getBoolean("widget.checking", false)

    fun setChecking(context: Context, on: Boolean) {
        prefs(context).edit().putBoolean("widget.checking", on).commit()
    }

    /**
     * Looks at every host the way the app's quick check does: a TCP
     * connection to its port. One that answers is online; one that doesn't
     * but can be woken is asleep. Tunneled hosts can't be reached from here
     * and keep what the app last said. Blocks; call off the main thread.
     */
    fun probe(context: Context) {
        val hosts = hosts(context)
        val previous = try {
            JSONObject(prefs(context).getString("widget.status", "{}") ?: "{}")
        } catch (e: Exception) { JSONObject() }
        val pool = Executors.newFixedThreadPool(6)
        val results = hosts.filter { !it.tunneled }.map { host ->
            host to pool.submit<Boolean> {
                try {
                    Socket().use { it.connect(InetSocketAddress(host.address, host.port), 1500) }
                    true
                } catch (e: Exception) {
                    false
                }
            }
        }
        val status = JSONObject()
        for (host in hosts.filter { it.tunneled }) {
            previous.optString(host.id).takeIf { it.isNotEmpty() }?.let { status.put(host.id, it) }
        }
        for ((host, up) in results) {
            val ok = try { up.get(4, TimeUnit.SECONDS) } catch (e: Exception) { false }
            status.put(host.id, if (ok) "online" else if (host.mac != null) "asleep" else "offline")
        }
        pool.shutdownNow()
        prefs(context).edit()
            .putString("widget.status", status.toString())
            .putLong("widget.checked", System.currentTimeMillis())
            .apply()
    }
}

/** The widget's rows. */
class HostsWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory = Factory(applicationContext)

    private class Factory(private val context: Context) : RemoteViewsFactory {
        private var hosts: List<WidgetHost> = emptyList()

        override fun onCreate() {}
        override fun onDataSetChanged() {
            hosts = WidgetData.hosts(context)
        }
        override fun onDestroy() {}
        override fun getCount() = hosts.size
        override fun getLoadingView(): RemoteViews? = null
        override fun getViewTypeCount() = 1
        override fun getItemId(position: Int) = hosts.getOrNull(position)?.id?.hashCode()?.toLong() ?: position.toLong()
        override fun hasStableIds() = true

        override fun getViewAt(position: Int): RemoteViews {
            val row = RemoteViews(context.packageName, R.layout.widget_host_row)
            val host = hosts.getOrNull(position) ?: return row
            val labels = WidgetData.labels(context)
            row.setTextViewText(R.id.row_label, host.label)
            row.setTextViewText(R.id.row_subtitle, host.subtitle)
            val status = WidgetData.status(context, host.id)
            row.setImageViewResource(
                R.id.row_dot,
                when (status) {
                    "online" -> R.drawable.widget_dot_online
                    "asleep" -> R.drawable.widget_dot_asleep
                    else -> R.drawable.widget_dot_offline
                },
            )
            labels.optJSONObject("status")?.optString(status ?: "")?.takeIf { it.isNotEmpty() }?.let {
                row.setContentDescription(R.id.row_dot, it)
            }
            row.setOnClickFillInIntent(
                R.id.row,
                Intent().putExtra(WidgetActionActivity.EXTRA_KIND, "connect")
                    .putExtra(MainActivity.EXTRA_HOST, host.id),
            )
            // The bolt, for machines that can be woken and aren't up.
            val wakeable = host.mac != null && status != "online"
            row.setViewVisibility(R.id.row_wake, if (wakeable) View.VISIBLE else View.GONE)
            if (wakeable) {
                labels.optString("wake").takeIf { it.isNotEmpty() }?.let {
                    row.setContentDescription(R.id.row_wake, "$it ${host.label}")
                }
                row.setOnClickFillInIntent(
                    R.id.row_wake,
                    Intent().putExtra(WidgetActionActivity.EXTRA_KIND, "wake")
                        .putExtra(MainActivity.EXTRA_HOST, host.id),
                )
            }
            return row
        }
    }
}

/**
 * Carries out a tap on a row: connecting opens the app on that host; waking
 * sends the packet from here, without opening anything, unless the host
 * wakes through an SSH relay, which needs the app. Never shows itself.
 */
class WidgetActionActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id = intent.getStringExtra(MainActivity.EXTRA_HOST)
        val host = WidgetData.hosts(this).firstOrNull { it.id == id }
        val kind = intent.getStringExtra(EXTRA_KIND)
        if (host == null) {
            finish()
            return
        }
        if (kind == "wake" && !host.relay && host.mac != null) {
            val labels = WidgetData.labels(this)
            val app = applicationContext
            Thread {
                val sent = MagicPacket.send(host.mac, host.address)
                android.os.Handler(android.os.Looper.getMainLooper()).post {
                    val message = labels.optString(if (sent) "sent" else "failed")
                        .replace("{host}", host.label)
                    // In the widget itself: a toast can be switched off.
                    if (message.isNotEmpty()) {
                        WidgetData.note(app, message)
                        Toast.makeText(app, message, Toast.LENGTH_SHORT).show()
                    }
                }
            }.start()
            finish()
            return
        }
        startActivity(
            Intent(this, MainActivity::class.java)
                .setAction(if (kind == "wake") MainActivity.ACTION_WAKE else MainActivity.ACTION_CONNECT)
                .putExtra(MainActivity.EXTRA_HOST, host.id)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
        )
        finish()
    }

    companion object {
        const val EXTRA_KIND = "kind"
    }
}
