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
  Future<Reachability> probe(Host host, {Host? via}) async =>
      (await _probe(host, via: via)).$1;

  /// A first check of [host] (or one asked for): as [probe], with whether
  /// the address answered a ping (null: none sent, or none could be). The
  /// others are pinged too, alongside their knock, to learn whether the
  /// address answers ping for the minute's rechecks ([recheck]).
  Future<(Reachability, bool?)> _probe(Host host, {Host? via}) async {
    final target = via ?? host;
    if (via == null && pingsFirst(host)) {
      final pinged = await ping(host.address);
      if (pinged == true) return (Reachability.reachable, pinged);
      return (await port(target), pinged);
    }
    final (pinged, knocked) = await (ping(target.address), port(target)).wait;
    return (knocked, pinged);
  }

  /// Whether [host]'s port takes a connection now, knocked on whatever it
  /// is: for the wait after a wake, since a machine answers ping seconds
  /// before its desktop or SSH listens, and connecting then fails (the
  /// server's reach.rs Checks::port).
  Future<Reachability> port(Host host) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host.address, host.port, timeout: timeout);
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

  /// What a minute's recheck of a host already checked once does with its
  /// ping ([ping]: a reply, none, or null where this device can't ping),
  /// whether the address has ever answered one ([answersPing]) and the last
  /// answer known ([last]): an answer without a knock, or a knock. As the
  /// server's reach.rs recheck_step; the cases are `rechecks` in
  /// design/host-probe.json. A knock on SSH every minute is what sshguard
  /// and fail2ban in their stricter modes ban for, and one on a Linux
  /// desktop puts a session in its tray.
  static RecheckStep recheckStep({
    required bool pingsFirst,
    required bool? ping,
    required bool answersPing,
    required bool? last,
  }) => switch (ping) {
    true when pingsFirst || last == true => RecheckStep.up,
    true => RecheckStep.knock,
    false when answersPing => RecheckStep.down,
    // Never answered one (a firewall that drops ping, as Windows' does by
    // default): its port decides, as the first check's does.
    false => RecheckStep.knock,
    null when pingsFirst => RecheckStep.unknown,
    null => RecheckStep.knock,
  };

  /// A minute's recheck of [host] (or the SSH host it is reached [via]):
  /// [recheckStep], knocking only when it says, with what [memory] knows
  /// and learning from it.
  Future<Reachability> recheck(
    Host host,
    ProbeMemory memory, {
    Host? via,
  }) async {
    final target = via ?? host;
    final first = via == null && pingsFirst(host);
    final pinged = await ping(target.address);
    final step = recheckStep(
      pingsFirst: first,
      ping: pinged,
      answersPing: memory.answersPing(target.address),
      last: memory.last(target, first),
    );
    final state = switch (step) {
      RecheckStep.up => Reachability.reachable,
      RecheckStep.down =>
        target.canWake ? Reachability.sleeping : Reachability.unreachable,
      RecheckStep.unknown => Reachability.untold,
      RecheckStep.knock => await port(target),
    };
    memory._learn(target, first, state, pinged);
    return state;
  }

  /// Probes many hosts at once. Bounded concurrency keeps a large host list
  /// from opening hundreds of sockets simultaneously, which some consumer
  /// routers handle badly. With [memory]: what was found is kept there, and,
  /// [recheck], each host it already knows is rechecked the minute's way
  /// ([recheck]) rather than checked anew.
  Future<Map<String, Reachability>> probeAll(
    Iterable<Host> hosts, {
    int concurrency = 8,
    ProbeMemory? memory,
    bool recheck = false,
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
        final via = jump == null ? null : byId[jump];
        final first = via == null && pingsFirst(host);
        if (memory != null && recheck && memory.knows(via ?? host, first)) {
          results[host.id] = await this.recheck(host, memory, via: via);
          continue;
        }
        final (state, pinged) = await _probe(host, via: via);
        memory?._learn(via ?? host, first, state, pinged);
        results[host.id] = state;
      }
    }

    await Future.wait(<Future<void>>[
      for (var i = 0; i < concurrency && i < queue.length; i++) worker(),
    ]);
    return results;
  }
}

/// What a minute's recheck does instead of a knock (see
/// [ReachabilityProbe.recheckStep]).
enum RecheckStep { up, down, unknown, knock }

/// What the checks have learned, for the minute's rechecks: which addresses
/// answer ping, and the last answer that was up or down for each thing
/// checked: where it's opened and how (its address, port and whether it's
/// pinged first, as the server's reach.rs keys its Target), so a host whose
/// address or port changed is a new question, checked fully.
class ProbeMemory {
  final Set<String> _answersPing = <String>{};
  final Map<String, bool> _last = <String, bool>{};
  final Set<String> _seen = <String>{};

  static String _key(Host target, bool pingsFirst) =>
      '${target.address.trim().toLowerCase()}|${target.port}|$pingsFirst';

  /// Whether [target], opened that way, has been checked before.
  bool knows(Host target, bool pingsFirst) =>
      _seen.contains(_key(target, pingsFirst));

  /// Whether [address] has ever answered a ping here.
  bool answersPing(String address) =>
      _answersPing.contains(address.trim().toLowerCase());

  /// [target]'s last answer that was up (true) or down (false).
  bool? last(Host target, bool pingsFirst) => _last[_key(target, pingsFirst)];

  void _learn(Host target, bool pingsFirst, Reachability state, bool? pinged) {
    final key = _key(target, pingsFirst);
    _seen.add(key);
    if (pinged == true) _answersPing.add(target.address.trim().toLowerCase());
    switch (state) {
      case Reachability.reachable:
        _last[key] = true;
      case Reachability.sleeping || Reachability.unreachable:
        _last[key] = false;
      case Reachability.unknown || Reachability.untold:
        break;
    }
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
