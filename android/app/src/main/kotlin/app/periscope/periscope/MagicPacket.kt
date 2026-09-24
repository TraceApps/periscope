package app.periscope.periscope

import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress

/**
 * Sends a Wake-on-LAN magic packet the way lib/features/wake/wake_service.dart
 * does: limited broadcast, the /24 broadcast of the host's address, and
 * unicast to the address itself, each to ports 9 and 7. Kept in Kotlin so
 * the Quick Settings tile can wake a machine without starting Flutter.
 */
object MagicPacket {
    /** False when [mac] is not six hex pairs. Blocks; call off the main thread. */
    fun send(mac: String, address: String?): Boolean {
        val hex = mac.replace(Regex("[^0-9a-fA-F]"), "")
        if (hex.length != 12) return false
        val macBytes = ByteArray(6) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
        val packet = ByteArray(6 + 16 * 6)
        for (i in 0 until 6) packet[i] = 0xFF.toByte()
        for (i in 0 until 16) System.arraycopy(macBytes, 0, packet, 6 + i * 6, 6)

        val targets = mutableListOf("255.255.255.255")
        val ipv4 = address?.let { Regex("""^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$""").matchEntire(it) }
        if (ipv4 != null) {
            val (a, b, c, _) = ipv4.destructured
            targets += "$a.$b.$c.255"
            targets += address
        }
        return try {
            DatagramSocket().use { socket ->
                socket.broadcast = true
                for (target in targets) {
                    val to = InetAddress.getByName(target)
                    for (port in intArrayOf(9, 7)) {
                        socket.send(DatagramPacket(packet, packet.size, to, port))
                    }
                }
            }
            true
        } catch (e: Exception) {
            false
        }
    }
}
