import 'dart:async';
import 'dart:io';

import '../model/host.dart';

/// Decides whether a host is up by opening a TCP connection to its port.
///
/// TCP rather than ICMP on purpose. Ping is frequently filtered independently
/// of the service, so it answers a question nobody asked; what the UI needs to
/// know is whether the thing you are about to connect to will accept a
/// connection.
class ReachabilityProbe {
  const ReachabilityProbe({this.timeout = const Duration(milliseconds: 1200)});

  final Duration timeout;

  Future<Reachability> probe(Host host) async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        host.address,
        host.port,
        timeout: timeout,
      );
      return Reachability.reachable;
    } on SocketException {
      // No answer. If we hold a MAC the host can probably be woken, which is a
      // materially different state to the user: one offers a button, the other
      // offers nothing.
      return host.canWake ? Reachability.sleeping : Reachability.unreachable;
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
    var next = 0;

    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= queue.length) return;
        final host = queue[i];
        results[host.id] = await probe(host);
      }
    }

    await Future.wait(<Future<void>>[
      for (var i = 0; i < concurrency && i < queue.length; i++) worker(),
    ]);
    return results;
  }
}
