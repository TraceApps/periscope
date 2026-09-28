import 'dart:async';
import 'dart:io';

import '../model/host.dart';

/// Decides whether a host is up by opening a TCP connection to its port.
///
/// TCP rather than ICMP on purpose. Ping is frequently filtered independently
/// of the service, so it answers a question nobody asked; what the UI needs to
/// know is whether the thing you are about to connect to will accept a
/// connection.
///
/// Except for remote desktops that aren't Windows: KDE's krdp (and other
/// Linux servers) starts a screen-sharing session the moment anything
/// connects, and the desktop announces "session started" for a status check
/// that never signs in. Those are pinged first, and only knocked on if the
/// ping goes unanswered (a sleeping machine, where the knock can't reach the
/// server anyway, or a firewall that drops ping).
class ReachabilityProbe {
  const ReachabilityProbe({
    this.timeout = const Duration(milliseconds: 1200),
    this.ping = pingOnce,
  });

  final Duration timeout;

  /// Whether a machine answers a ping: true, false, or null where this
  /// device can't ping.
  final Future<bool?> Function(String address) ping;

  /// Whether [host] is pinged before its port is knocked on (see the class
  /// comment): a remote desktop not known to be Windows.
  static bool pingsFirst(Host host) =>
      (host.protocol == Protocol.rdp || host.protocol == Protocol.vnc) &&
      host.os?.id != 'windows';

  /// Probes [host], or the SSH host it is reached [via]: a host behind a
  /// tunnel usually does not answer directly, and the tunnel's end is what
  /// decides whether connecting will work.
  Future<Reachability> probe(Host host, {Host? via}) async {
    final target = via ?? host;
    if (via == null && pingsFirst(host) && await ping(host.address) == true) {
      return Reachability.reachable;
    }
    Socket? socket;
    try {
      socket = await Socket.connect(
        target.address,
        target.port,
        timeout: timeout,
      );
      return Reachability.reachable;
    } on SocketException {
      // No answer. If we hold a MAC the host can probably be woken, which is a
      // materially different state to the user: one offers a button, the other
      // offers nothing.
      return target.canWake ? Reachability.sleeping : Reachability.unreachable;
    } catch (_) {
      return Reachability.unknown;
    } finally {
      await socket?.close();
    }
  }

  /// Probes many hosts at once. Bounded concurrency keeps a large host list
  /// from opening hundreds of sockets simultaneously, which some consumer
  /// routers handle badly.
  Future<Map<String, Reachability>> probeAll(
    Iterable<Host> hosts, {
    int concurrency = 8,
  }) async {
    final results = <String, Reachability>{};
    final queue = hosts.toList();
    final byId = <String, Host>{for (final h in queue) h.id: h};
    var next = 0;

    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= queue.length) return;
        final host = queue[i];
        final jump = host.jumpHostId;
        results[host.id] = await probe(
          host,
          via: jump == null ? null : byId[jump],
        );
      }
    }

    await Future.wait(<Future<void>>[
      for (var i = 0; i < concurrency && i < queue.length; i++) worker(),
    ]);
    return results;
  }
}

/// One ping to [address] with the system's own `ping`, which every desktop
/// and Android has and which needs no privileges: true for a reply, false
/// for none, null where it can't be run.
Future<bool?> pingOnce(String address) async {
  final args = Platform.isWindows
      ? <String>['-n', '1', '-w', '1000', address]
      : Platform.isMacOS || Platform.isIOS
      ? <String>['-c', '1', '-t', '1', address]
      : <String>['-c', '1', '-W', '1', address];
  try {
    final r = await Process.run(
      'ping',
      args,
    ).timeout(const Duration(seconds: 3));
    // Windows' ping exits 0 for "destination unreachable" from a router,
    // so a reply is what counts there.
    if (Platform.isWindows) {
      return r.exitCode == 0 && '${r.stdout}'.contains('TTL=');
    }
    return r.exitCode == 0;
  } on TimeoutException {
    return false;
  } catch (_) {
    return null;
  }
}
