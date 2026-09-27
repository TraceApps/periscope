import 'dart:async';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/widgets.dart';

import '../../app/app_scope.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../terminal/ssh_connect_flow.dart';
import '../terminal/ssh_client_service.dart';
import 'router_networks.dart';
import 'wake_relay.dart';
import 'wake_router.dart';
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

  Future<WakeResult> send() async {
    final mac = normalizeMac(host.macAddress ?? '');
    if (mac == null) {
      debugPrint('WAKE ${host.label}: no usable MAC (${host.macAddress})');
      return WakeResult(
        targets: const <String>[],
        arpCaveat: false,
        error: tr.wakeNoMac,
      );
    }
    // The machine's address, for choosing the router that serves its
    // network and the side of that router it's on.
    final target = await resolveIpv4(host.address);
    if (!context.mounted) {
      return WakeResult(targets: const <String>[], arpCaveat: false);
    }
    final relay = effectiveWakeRelay(
      AppScope.of(context),
      host,
      resolved: target,
    );
    debugPrint(
      'WAKE ${host.label} ($mac, ${host.address}'
      '${target == null ? '' : ' = ${intToIpv4(target)}'}): '
      '${relay == null ? 'from this device' : 'through ${relay.label} '
                'at ${relay.address}:${relay.port}${host.wakeViaId == null ? ' (router)' : ''}'}',
    );
    if (relay == null) {
      return AppScope.of(context).wake
          .wake(mac: mac, address: host.address, sameSubnet: false);
    }
    return _sendThrough(relay, mac, target);
  }

  /// The relay's interfaces, and what they say about the networks it
  /// serves, kept for the next choice of router. Empty if it can't say.
  Future<List<RouterInterface>> _interfaces(
    SSHClient client,
    Host relay,
  ) async {
    try {
      final out = await client
          .run(routerInterfacesCommand())
          .timeout(const Duration(seconds: 10));
      final interfaces = parseRouterInterfaces(terminalDecoder.convert(out));
      debugPrint(
        'WAKE through ${relay.label}: interfaces ${interfaces.join(', ')}',
      );
      if (context.mounted) {
        await rememberRouterNetworks(
          AppScope.of(context).settings,
          relay.id,
          interfaces,
        );
      }
      return interfaces;
    } catch (e) {
      debugPrint('WAKE through ${relay.label}: no interface list ($e)');
      return const <RouterInterface>[];
    }
  }

  Future<WakeResult> _sendThrough(Host relay, String mac, int? target) async {
    var client = _relayClient;
    if (client == null || client.isClosed) {
      client = await openSshClient(context, relay);
      if (client == null) {
        debugPrint('WAKE through ${relay.label}: could not sign in');
        return WakeResult(
          targets: const <String>[],
          arpCaveat: false,
          error: tr.wakeRelayUnreachable(relay.label),
        );
      }
      _relayClient = client;
    }
    try {
      final on = interfacesToWake(await _interfaces(client, relay), target);
      if (on.isNotEmpty) {
        debugPrint(
          'WAKE through ${relay.label}: on ${on.map((i) => '${i.name} (${i.net})').join(', ')}',
        );
      }
      final session = await client.execute(
        relayWakeCommand(
          mac,
          interfaces: <String>[for (final i in on) i.name],
          broadcasts: <String>[for (final i in on) intToIpv4(i.net.broadcast)],
        ),
      );
      final errors = StringBuffer();
      final errSub = session.stderr.listen(
        (d) => errors.write(terminalDecoder.convert(d)),
      );
      await session.stdout.drain<void>();
      await session.done;
      await errSub.cancel();
      debugPrint(
        'WAKE through ${relay.label}: exit ${session.exitCode}'
        '${errors.isEmpty ? '' : ', stderr: ${errors.toString().trim()}'}',
      );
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
      debugPrint('WAKE through ${relay.label} failed: $e');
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

/// Where routers and servers keep their admin tools, added to the search
/// path: an SSH command often gets a short one without them (Asuswrt keeps
/// `ether-wake` in /usr/sbin).
const String sbinPath = '/usr/sbin:/sbin:/usr/local/sbin';

/// A shell command that wakes [mac] from wherever it runs, with whichever
/// tool that machine has: `wakeonlan` or `wol` on most Linux machines,
/// `ether-wake` on routers (ASUS firmware bridges its LAN as `br0`,
/// OpenWrt as `br-lan`), or Python as a last resort.
///
/// With [interfaces] (and their networks' [broadcasts]), it sends there
/// first: every one of them, so a router with a VLAN per network reaches
/// the machine on its own VLAN rather than only the main LAN. Only if that
/// sends nothing does it fall back to the first tool and interface that
/// work.
///
/// Each tool is simply tried rather than looked up first: a router's
/// BusyBox shell may have no `command -v`, and "not found" (exit 127) just
/// moves on. Exits 0 once one works, 1 if a tool ran but none succeeded,
/// and 127 if there was nothing to send with. [extraPath] is added to the
/// search path (tests leave it out, so nothing real is sent).
///
/// [mac] must already be normalized (six colon-separated hex pairs), which
/// is what keeps it safe to put in a command.
String relayWakeCommand(
  String mac, {
  List<String> interfaces = const <String>[],
  List<String> broadcasts = const <String>[],
  String extraPath = sbinPath,
}) {
  if (!RegExp(r'^([0-9a-f]{2}:){5}[0-9a-f]{2}$').hasMatch(mac)) {
    throw ArgumentError.value(mac, 'mac', 'not a normalized MAC address');
  }
  for (final i in interfaces) {
    if (!safeInterfaceName.hasMatch(i)) {
      throw ArgumentError.value(i, 'interfaces', 'not an interface name');
    }
  }
  for (final b in broadcasts) {
    if (ipv4ToInt(b) == null) {
      throw ArgumentError.value(b, 'broadcasts', 'not an IPv4 address');
    }
  }
  final hex = mac.replaceAll(':', '');
  final path = extraPath.isEmpty
      ? ''
      : 'PATH="\$PATH:$extraPath"; export PATH; ';
  String python(String to) =>
      "python3 -c \"import socket;s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM);"
      "s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1);"
      "s.sendto(b'\\\\xff'*6+bytes.fromhex('$hex')*16,('$to',9))\"";
  // Every chosen interface gets the packet; any success counts.
  final targeted = interfaces.isEmpty
      ? ''
      : 's() { "\$@" >/dev/null 2>&1; r=\$?; '
            '[ \$r -eq 0 ] && ok=1; [ \$r -ne 0 ] && [ \$r -ne 127 ] && f=1; }; '
            'for w in ether-wake etherwake; do for i in ${interfaces.join(' ')}; do '
            's \$w -i "\$i" "\$m"; done; done; '
            '[ \$ok -eq 1 ] && exit 0; '
            '${broadcasts.map((b) => 's wakeonlan -i $b "\$m"; ').join()}'
            '[ \$ok -eq 1 ] && exit 0; '
            '${broadcasts.map((b) => 's ${python(b)}; ').join()}'
            '[ \$ok -eq 1 ] && exit 0; ';
  return '${path}m=$mac; f=0; ok=0; '
      '$targeted'
      't() { "\$@" >/dev/null 2>&1; r=\$?; '
      '[ \$r -eq 0 ] && exit 0; [ \$r -ne 127 ] && f=1; }; '
      't wakeonlan "\$m"; t wol "\$m"; '
      'for w in ether-wake etherwake; do '
      'for i in br0 br-lan eth0 \$(ls /sys/class/net 2>/dev/null); do '
      't \$w -i "\$i" "\$m"; done; done; '
      't ${python('255.255.255.255')}; '
      '[ \$f -eq 1 ] && { echo "a wake tool ran but failed (PATH=\$PATH)" >&2; exit 1; }; '
      'echo "no wake tool (PATH=\$PATH)" >&2; exit 127';
}
