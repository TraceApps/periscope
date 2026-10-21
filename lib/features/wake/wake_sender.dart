import 'dart:async';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/widgets.dart';

import '../../app/app_scope.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../terminal/ssh_connect_flow.dart';
import '../terminal/ssh_client_service.dart';
import 'router_networks.dart';
import 'wake_log.dart';
import 'wake_relay.dart';
import 'wake_router.dart';
import 'wake_service.dart';
import '../terminal/ssh_run.dart';

/// Sends a host's magic packet the way the host is set up to be woken:
/// from this device, or from an SSH host on its network.
///
/// From this device, the packet goes by broadcast and by unicast to the
/// host's address (see [WakeService]); from another network only the
/// unicast can arrive, and only while the last router still remembers the
/// sleeping machine. A relay on the host's own network broadcasts there,
/// which always works. Keeps the relay's SSH connection for resends, until
/// [close]. Every step goes to [log] (the diagnostics log, and the waking
/// dialog's Details).
class WakeSender {
  WakeSender(this.context, this.host, {WakeLog? log, this.routeWhy})
    : log = log ?? WakeLog(host.label);

  final BuildContext context;
  final Host host;
  final WakeLog log;

  /// Why it goes through its relay, where the caller knows better than
  /// [wakeRouteReason] (the server named the router).
  final String? routeWhy;

  SSHClient? _relayClient;
  int _sends = 0;

  Future<WakeResult> send() async {
    final first = _sends++ == 0;
    final mac = normalizeMac(host.macAddress ?? '');
    if (mac == null) {
      log.add('no usable MAC (${host.macAddress ?? 'none'})');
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
    final scope = AppScope.of(context);
    final relay = effectiveWakeRelay(scope, host, resolved: target);
    if (first) {
      log.add(
        'MAC $mac (${host.fromServer ? "the computer's agent report" : 'host setting'}), '
        'address ${addressText(host.address, target)}',
      );
      final why =
          routeWhy ??
          wakeRouteReason(
            host,
            relay,
            scope.hosts.hosts,
            scope.settings.wakeRouters,
            resolved: target,
          );
      log.add(
        relay == null
            ? 'route: from this device ($why)'
            : 'route: through ${relay.label} at ${relay.address}:${relay.port} ($why)',
      );
    }
    if (relay == null) {
      // Straight to its address too, looked up when it's a name.
      final to = ipv4ToInt(host.address) != null || target == null
          ? host.address
          : intToIpv4(target);
      final r = await scope.wake.wake(mac: mac, address: to, sameSubnet: false);
      log.add(
        r.sent
            ? 'sent from this device to ${r.targets.join(', ')}'
            : 'not sent from this device: ${r.error}',
      );
      // The service's error is a raw socket exception, kept for the log
      // above; the user sees a plain sentence instead.
      if (!r.sent) {
        return WakeResult(
          targets: const <String>[],
          arpCaveat: false,
          error: tr.wakeSendFailed,
        );
      }
      return r;
    }
    return _sendThrough(relay, mac, target);
  }

  Future<WakeResult> _sendThrough(Host relay, String mac, int? target) async {
    var client = _relayClient;
    if (client == null || client.isClosed) {
      client = await openSshClient(context, relay);
      if (client == null) {
        log.add('could not sign in to ${relay.label}');
        return WakeResult(
          targets: const <String>[],
          arpCaveat: false,
          error: tr.wakeRelayUnreachable(relay.label),
        );
      }
      log.add('signed in to ${relay.label}');
      _relayClient = client;
    }
    final settings = context.mounted ? AppScope.of(context).settings : null;
    final result = await wakeThroughShell(
      _SshShell(client),
      relay,
      mac,
      target,
      log,
      remember: settings == null
          ? null
          : (interfaces) =>
                rememberRouterNetworks(settings, relay.id, interfaces),
    );
    if (result.error != null && client.isClosed) _relayClient = null;
    return result;
  }

  void close() {
    _relayClient?.close();
    _relayClient = null;
  }
}

/// [name] and what it resolved to, for the wake's log.
String addressText(String name, int? resolved) {
  if (resolved == null) {
    return name.isEmpty ? 'none' : '$name (not resolved to IPv4)';
  }
  final ip = intToIpv4(resolved);
  return ip == name ? name : '$name = $ip';
}

/// Runs [command] on [router] from this device, signed in as the app keeps
/// that host (Check From the Network through a Wake Router the server can't
/// sign in to); null when it couldn't sign in.
Future<String?> routerOutput(
  BuildContext context,
  Host router,
  String command,
) async {
  final client = await openSshClient(context, router);
  if (client == null) return null;
  try {
    return await _SshShell(client).output(command);
  } finally {
    client.close();
  }
}

/// What a wake through a router needs from its SSH connection: a command's
/// output (its interfaces), and a command's exit status and errors (the
/// wake itself). An SSH client in the app, a stand-in in tests.
abstract class RouterShell {
  Future<String> output(String command);

  Future<(int?, String)> run(String command);
}

class _SshShell implements RouterShell {
  _SshShell(this.client);

  final SSHClient client;

  @override
  Future<String> output(String command) async => terminalDecoder.convert(
    await client.runWithin(command, const Duration(seconds: 10)),
  );

  @override
  Future<(int?, String)> run(String command) async {
    final session = await client.execute(command);
    final errors = StringBuffer();
    final errSub = session.stderr.listen(
      (d) => errors.write(terminalDecoder.convert(d)),
    );
    await session.stdout.drain<void>();
    await session.done;
    await errSub.cancel();
    return (session.exitCode, errors.toString().trim());
  }
}

/// Wakes [mac] through [relay] over [shell]: lists its interfaces (kept with
/// [remember], for the next choice of router), picks those on [target]'s
/// network, and runs the wake command there, writing each step to [log]:
/// the interfaces, the ones chosen, the exact command, its exit status and
/// errors.
Future<WakeResult> wakeThroughShell(
  RouterShell shell,
  Host relay,
  String mac,
  int? target,
  WakeLog log, {
  Future<void> Function(List<RouterInterface> interfaces)? remember,
}) async {
  try {
    List<RouterInterface> interfaces;
    try {
      interfaces = parseRouterInterfaces(
        await shell.output(routerInterfacesCommand()),
      );
      log.add(
        interfaces.isEmpty
            ? 'interfaces: none listed'
            : 'interfaces: ${interfaces.join('; ')}',
      );
      if (remember != null) await remember(interfaces);
    } catch (e) {
      log.add('interfaces: could not list them ($e)');
      interfaces = const <RouterInterface>[];
    }
    final on = interfacesToWake(interfaces, target);
    final names = on.map((i) => i.name).join(', ');
    final matched = target != null && on.any((i) => i.net.contains(target));
    log.add(
      on.isEmpty
          ? 'chosen: none, so every tool and interface it has'
          : matched
          ? "chosen: $names (on the computer's network)"
          : "chosen: $names (every LAN side: none is on the computer's network)",
    );
    final command = relayWakeCommand(
      mac,
      interfaces: <String>[for (final i in on) i.name],
      broadcasts: <String>[for (final i in on) intToIpv4(i.net.broadcast)],
    );
    log.add('command: $command');
    final (exit, errors) = await shell.run(command);
    log.add(
      'exit ${exit ?? 'status unknown'}${errors.isEmpty ? '' : ', stderr: $errors'}',
    );
    if (exit == 127) {
      return WakeResult(
        targets: const <String>[],
        arpCaveat: false,
        error: tr.wakeRelayNoTool(relay.label),
      );
    }
    if (exit != 0) {
      return WakeResult(
        targets: const <String>[],
        arpCaveat: false,
        // The router's own error output is in the log above; the dialog
        // says it in a sentence.
        error: tr.wakeRelayFailed(relay.label),
      );
    }
    return WakeResult(
      targets: <String>[relay.label],
      arpCaveat: false,
      through: <String>[relay.label],
    );
  } catch (e) {
    log.add('through ${relay.label} failed: $e');
    return WakeResult(
      targets: const <String>[],
      arpCaveat: false,
      error: tr.wakeRelayFailed(relay.label),
    );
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
