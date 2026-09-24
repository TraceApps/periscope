import 'dart:async';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/widgets.dart';

import '../../app/app_scope.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../terminal/ssh_connect_flow.dart';
import '../terminal/ssh_client_service.dart';
import 'wake_service.dart';

/// Sends a host's magic packet the way the host is set up to be woken:
/// from this device, or from an SSH host on its network.
///
/// From this device, the packet goes by broadcast and by unicast to the
/// host's address (see [WakeService]); from another network only the
/// unicast can arrive, and only while the last router still remembers the
/// sleeping machine. A relay on the host's own network broadcasts there,
/// which always works. Keeps the relay's SSH connection for resends, until
/// [close].
class WakeSender {
  WakeSender(this.context, this.host);

  final BuildContext context;
  final Host host;
  SSHClient? _relayClient;

  Host? get _relay {
    final id = host.wakeViaId;
    if (id == null) return null;
    return AppScope.of(context).hosts.hosts
        .where((h) => h.id == id)
        .firstOrNull;
  }

  Future<WakeResult> send() async {
    final mac = normalizeMac(host.macAddress ?? '');
    if (mac == null) {
      return WakeResult(
        targets: const <String>[],
        arpCaveat: false,
        error: tr.wakeNoMac,
      );
    }
    final relay = _relay;
    if (relay == null) {
      return AppScope.of(context).wake
          .wake(mac: mac, address: host.address, sameSubnet: false);
    }
    return _sendThrough(relay, mac);
  }

  Future<WakeResult> _sendThrough(Host relay, String mac) async {
    var client = _relayClient;
    if (client == null || client.isClosed) {
      client = await openSshClient(context, relay);
      if (client == null) {
        return WakeResult(
          targets: const <String>[],
          arpCaveat: false,
          error: tr.wakeRelayUnreachable(relay.label),
        );
      }
      _relayClient = client;
    }
    try {
      final session = await client.execute(relayWakeCommand(mac));
      final errors = StringBuffer();
      final errSub = session.stderr.listen(
        (d) => errors.write(terminalDecoder.convert(d)),
      );
      await session.stdout.drain<void>();
      await session.done;
      await errSub.cancel();
      if (session.exitCode == 127) {
        return WakeResult(
          targets: const <String>[],
          arpCaveat: false,
          error: tr.wakeRelayNoTool(relay.label),
        );
      }
      if (session.exitCode != 0) {
        final detail = errors.toString().trim();
        return WakeResult(
          targets: const <String>[],
          arpCaveat: false,
          error: detail.isEmpty ? tr.wakeRelayFailed(relay.label) : detail,
        );
      }
      return WakeResult(targets: <String>[relay.label], arpCaveat: false);
    } catch (e) {
      _relayClient = null;
      return WakeResult(
        targets: const <String>[],
        arpCaveat: false,
        error: '$e',
      );
    }
  }

  void close() {
    _relayClient?.close();
    _relayClient = null;
  }
}

/// A shell command that wakes [mac] from wherever it runs, with whichever
/// tool that machine has: `wakeonlan` or `wol` on most Linux machines,
/// `ether-wake` on routers (ASUS firmware bridges its LAN as `br0`,
/// OpenWrt as `br-lan`), or Python as a last resort. Exits 127 when there
/// is nothing to send with.
///
/// [mac] must already be normalized (six colon-separated hex pairs), which
/// is what keeps it safe to put in a command.
String relayWakeCommand(String mac) {
  assert(RegExp(r'^([0-9a-f]{2}:){5}[0-9a-f]{2}$').hasMatch(mac));
  final hex = mac.replaceAll(':', '');
  return 'm=$mac; '
      'if command -v wakeonlan >/dev/null 2>&1; then wakeonlan "\$m"; exit \$?; fi; '
      'if command -v wol >/dev/null 2>&1; then wol "\$m"; exit \$?; fi; '
      'for w in ether-wake etherwake; do '
      'if command -v \$w >/dev/null 2>&1; then '
      'for i in br0 br-lan eth0 \$(ls /sys/class/net 2>/dev/null); do '
      '\$w -i "\$i" "\$m" 2>/dev/null && exit 0; done; fi; done; '
      'if command -v python3 >/dev/null 2>&1; then '
      "python3 -c \"import socket;s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM);"
      "s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1);"
      "s.sendto(b'\\\\xff'*6+bytes.fromhex('$hex')*16,('255.255.255.255',9))\"; "
      'exit \$?; fi; '
      'echo "no wake tool" >&2; exit 127';
}
