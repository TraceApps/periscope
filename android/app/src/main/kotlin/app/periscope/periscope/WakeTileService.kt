package app.periscope.periscope

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * A Quick Settings tile that wakes one chosen host.
 *
 * The host is set from the app (Settings, Connections) and kept in shared
 * preferences, since the tile runs without Flutter. A host woken from this
 * device gets its packet straight from here; one woken through an SSH relay
 * needs the app, which the tile opens to do it.
 */
class WakeTileService : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        refresh(null)
    }

    override fun onClick() {
        super.onClick()
        val host = TileHost.load(this)
        if (host == null) {
            open(Intent(this, MainActivity::class.java))
            return
        }
        if (host.relay) {
            open(
                Intent(this, MainActivity::class.java)
                    .setAction(MainActivity.ACTION_WAKE)
                    .putExtra(MainActivity.EXTRA_HOST, host.id),
            )
            return
        }
        refresh(host.sendingLabel)
        Thread {
            val sent = MagicPacket.send(host.mac, host.address)
            Handler(Looper.getMainLooper()).post {
                refresh(if (sent) host.sentLabel else host.failedLabel)
                // Back to the host's name after a moment.
                Handler(Looper.getMainLooper()).postDelayed({ refresh(null) }, 3000)
            }
        }.start()
    }

    private fun open(intent: Intent) {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(
                PendingIntent.getActivity(this, 2, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT),
            )
        } else {
            @Suppress("DEPRECATION", "StartActivityAndCollapseDeprecated")
            startActivityAndCollapse(intent)
        }
    }

    private fun refresh(status: String?) {
        val tile = qsTile ?: return
        val host = TileHost.load(this)
        tile.icon = Icon.createWithResource(this, R.drawable.ic_tile_wake)
        tile.label = host?.label ?: TileHost.defaultLabel(this)
        tile.state = if (host == null) Tile.STATE_INACTIVE else Tile.STATE_ACTIVE
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = status ?: host?.subtitle
        }
        tile.updateTile()
    }
}

/** The host the tile wakes, as the app last described it. */
data class TileHost(
    val id: String,
    val label: String,
    val mac: String,
    val address: String?,
    val relay: Boolean,
    val subtitle: String,
    val sendingLabel: String,
    val sentLabel: String,
    val failedLabel: String,
) {
    companion object {
        private const val PREFS = "periscope"

        fun load(context: Context): TileHost? {
            val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val id = p.getString("tile.id", null) ?: return null
            val mac = p.getString("tile.mac", null) ?: return null
            return TileHost(
                id = id,
                label = p.getString("tile.label", null) ?: return null,
                mac = mac,
                address = p.getString("tile.address", null),
                relay = p.getBoolean("tile.relay", false),
                subtitle = p.getString("tile.subtitle", "") ?: "",
                sendingLabel = p.getString("tile.sending", "") ?: "",
                sentLabel = p.getString("tile.sent", "") ?: "",
                failedLabel = p.getString("tile.failed", "") ?: "",
            )
        }

        fun defaultLabel(context: Context): String =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString("tile.default", null) ?: "Wake-on-LAN"

        /** Saves [values] (null clears the host) and asks the tile to redraw. */
        fun save(context: Context, values: Map<String, Any?>?) {
            val edit = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            for (key in listOf("id", "label", "mac", "address", "relay", "subtitle", "sending", "sent", "failed")) {
                edit.remove("tile.$key")
            }
            values?.forEach { (k, v) ->
                when (v) {
                    is String -> edit.putString("tile.$k", v)
                    is Boolean -> edit.putBoolean("tile.$k", v)
                }
            }
            edit.apply()
            TileService.requestListeningState(
                context,
                android.content.ComponentName(context, WakeTileService::class.java),
            )
        }
    }
}
