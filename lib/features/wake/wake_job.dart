import 'package:flutter/widgets.dart';

import '../../app/app_scope.dart';
import '../../l10n/l10n.dart';
import '../hosts/data/reachability_probe.dart';
import '../hosts/model/host.dart';
import '../server/periscope_server.dart';
import 'wake_log.dart';
import 'wake_sender.dart';
import 'wake_service.dart';

/// One wake, as the waking dialog runs it: how the packet is sent, how to
/// tell the machine is up, and what to say while it waits. A fresh job is
/// made for every wait (Keep Trying starts another).
abstract class WakeJob {
  /// The machine's name, for the dialog's title.
  String get label;

  /// What this wake did, line by line (the dialog's Details, and the
  /// diagnostics log).
  WakeLog get log;

  /// Sends the wake: the first time, then the resends while waiting.
  Future<WakeResult> send();

  /// Whether the machine is up yet.
  Future<bool> isUp();

  /// The body while waiting: [count] wakes sent, [elapsed] so far.
  String waiting(AppLocalizations l, int count, String elapsed);

  /// The body once it didn't answer in time: [arpCaveat] when a wake went
  /// straight to its address, which only works while the router remembers
  /// it.
  String timedOut(AppLocalizations l, {required bool arpCaveat}) =>
      arpCaveat ? l.wakeTimedOutArp : l.wakeTimedOutFirmware;

  /// Lets go of anything kept for the resends (a router's SSH connection).
  void close() {}
}

/// A saved host: woken from this device or through its router, up once its
/// service port answers.
class HostWakeJob extends WakeJob {
  HostWakeJob(BuildContext context, Host host)
    : this._(context, host, WakeLog(host.label));

  HostWakeJob._(BuildContext context, this.host, this.log)
    : _sender = WakeSender(context, host, log: log),
      _probe = AppScope.of(context).probe;

  final Host host;
  @override
  final WakeLog log;
  final WakeSender _sender;
  final ReachabilityProbe _probe;

  @override
  String get label => host.label;

  @override
  Future<WakeResult> send() => _sender.send();

  /// Its port, knocked on each time: a machine answers ping seconds before
  /// its desktop or SSH listens, and connecting then would fail.
  @override
  Future<bool> isUp() async =>
      await _probe.port(host) == Reachability.reachable;

  @override
  String waiting(AppLocalizations l, int count, String elapsed) =>
      l.wakeWaiting(host.protocol.label, '${host.port}', count, elapsed);

  @override
  void close() => _sender.close();
}

/// Calls the server's API: [PeriscopeServer.api], or a stand-in in tests.
typedef ServerApi = Future<Object?> Function(
  String method,
  String path, {
  Object? body,
});

/// One of the server's computers: the server wakes it (through an agent on
/// its network, or straight to its address), up once its agent is back
/// online. When the server answers that a Wake Router's sign-in is needed,
/// the wake goes through that router from this device instead, with the
/// sign-in kept here, as a saved host's would. A computer with a Wake
/// Through saved here goes through that host from this device from the
/// start, without asking the server first.
class ServerWakeJob extends WakeJob {
  ServerWakeJob({
    required this.id,
    required this.label,
    required this.api,
    required this.hosts,
    required this.sendThrough,
    this.wakeVia,
    this.onUp,
    WakeLog? log,
  }) : log = log ?? WakeLog(label);

  /// A job for computer [id] of the signed-in server, from [context].
  /// [wakeVia] is its Wake Through, where the caller has it fresher than
  /// the server's list.
  factory ServerWakeJob.of(
    BuildContext context,
    int id,
    String label, {
    String? wakeVia,
  }) {
    final scope = AppScope.of(context);
    final server = scope.server!;
    final senders = <WakeSender>[];
    final log = WakeLog(label);
    late final ServerWakeJob job;
    return job =
        ServerWakeJob(
            id: id,
            label: label,
            log: log,
            api: server.api,
            hosts: () => scope.hosts.hosts,
            wakeVia:
                wakeVia ??
                server.devices.where((d) => d.id == id).firstOrNull?.wakeVia,
            sendThrough: (host) {
              if (!context.mounted) {
                return Future<WakeResult>.value(
                  const WakeResult(targets: <String>[], arpCaveat: false),
                );
              }
              // Kept for the resends, so the router is signed in to once.
              if (senders.isEmpty) {
                senders.add(
                  WakeSender(context, host, log: log, routeWhy: job.routeWhy),
                );
              }
              return senders.first.send();
            },
            onUp: () => server.refresh(),
          )
          .._closeSenders = () {
            for (final s in senders) {
              s.close();
            }
          };
  }

  final int id;
  @override
  final String label;
  @override
  final WakeLog log;
  final ServerApi api;

  /// This device's saved hosts, for the router the server names.
  final List<Host> Function() hosts;

  /// The SSH host the person wakes it through (its Wake Through, by the id
  /// kept here), if they set one.
  final String? wakeVia;

  /// Sends the wake from this device through the router set as [host]'s
  /// Wake Through (see [WakeSender]).
  final Future<WakeResult> Function(Host host) sendThrough;

  /// Called once it's up (the server's list is fetched again).
  final Future<void> Function()? onUp;

  void Function()? _closeSenders;
  int _sends = 0;

  /// The computer, as a host woken through the router, once the server
  /// asked for that router's sign-in.
  Host? _viaRouter;

  /// Why it goes through that router from this device, for the log.
  String? routeWhy;

  @override
  Future<WakeResult> send() async {
    final routed = _viaRouter;
    if (routed != null) return sendThrough(routed);
    // Its Wake Through, when that host is saved here: straight through it.
    final via = wakeVia;
    if (_sends == 0 && via != null) {
      final own = hosts()
          .where((h) => h.id == via && h.protocol == Protocol.ssh)
          .firstOrNull;
      if (own != null) {
        _sends++;
        routeWhy =
            'its Wake Through, saved here, so from this device without '
            'asking the server';
        return _through(own);
      }
      log.add(
        "its Wake Through ($via) isn't saved here, so the server wakes it",
      );
    }
    final again = _sends++ > 0;
    log.add(
      again
          ? 'asking the server to send it again'
          : 'asking the server to wake it',
    );
    final Object? answer;
    try {
      answer = await api(
        'POST',
        '/devices/$id/wake',
        // A resend isn't written to Activity again.
        body: again ? const <String, Object>{'again': true} : null,
      );
    } on ServerException catch (e) {
      log.add('server: ${e.message}');
      log.addAll(_lines(e.data?['log']));
      return WakeResult(
        targets: const <String>[],
        arpCaveat: false,
        error: e.message,
      );
    }
    final r = answer is Map
        ? answer.cast<String, Object?>()
        : const <String, Object?>{};
    log.add('server: ${describeWakeAnswer(r)}');
    log.addAll(_lines(r['log']));
    if (r['ask'] != null) {
      // A resend's answer is only counted as one when it went out.
      if (again) {
        return const WakeResult(targets: <String>[], arpCaveat: false);
      }
      return _askedForRouter(r);
    }
    return WakeResult(
      targets: <String>[wakeWhere(r)],
      arpCaveat: r['unicast'] == true,
      through: wakeThrough(r),
    );
  }

  /// The server needs the sign-in of the Wake Router it chose: the router
  /// is a saved host here, so the wake goes through it from this device.
  Future<WakeResult> _askedForRouter(Map<String, Object?> r) async {
    final routerId = r['router'] as String?;
    final via = r['via'] as String? ?? '';
    final router = hosts().where((h) => h.id == routerId).firstOrNull;
    if (router == null) {
      log.add("$via isn't saved here, so its sign-in can't be used");
      return WakeResult(
        targets: const <String>[],
        arpCaveat: false,
        error: tr.wakeRouterNotHere(via),
      );
    }
    routeWhy = 'the Wake Router the server chose, with the sign-in saved here';
    return _through(router);
  }

  /// The wake through [router] from this device, the computer as a host
  /// woken through it (kept for the resends).
  Future<WakeResult> _through(Host router) async {
    final (address, mac) = await _wakeAddress();
    if (mac == null) {
      log.add("no MAC in the computer's agent report");
      return WakeResult(
        targets: const <String>[],
        arpCaveat: false,
        error: tr.wakeNoMac,
      );
    }
    final host = _viaRouter = Host(
      id: '${PeriscopeServer.hostPrefix}$id',
      label: label,
      address: address ?? '',
      protocol: Protocol.agent,
      port: 0,
      macAddress: mac,
      wakeViaId: router.id,
    );
    return sendThrough(host);
  }

  /// Where a router finds the computer, as the server picks it: its first
  /// wired or Wi-Fi IPv4 address, and the MAC of that network (else its
  /// first MAC).
  Future<(String?, String?)> _wakeAddress() async {
    try {
      return computerWakeAddress(await api('GET', '/devices/$id'));
    } on ServerException {
      return (null, null);
    }
  }

  @override
  Future<bool> isUp() async {
    try {
      final d = await api('GET', '/devices/$id');
      final up = d is Map && d['online'] == true;
      if (up) await onUp?.call();
      return up;
    } on ServerException {
      return false;
    }
  }

  @override
  String waiting(AppLocalizations l, int count, String elapsed) =>
      l.wakeWaitingComputer(label, count, elapsed);

  /// Worded for a computer (not "the host"), pointing at Check From the
  /// Network, which the dialog offers beside it.
  @override
  String timedOut(AppLocalizations l, {required bool arpCaveat}) => arpCaveat
      ? l.wakeTimedOutArpComputer
      : l.wakeTimedOutFirmwareComputer;

  /// The address it's woken at (for Check From the Network), or null.
  Future<String?> wakeAddress() async => (await _wakeAddress()).$1;

  @override
  void close() => _closeSenders?.call();
}

/// The address and MAC a server's computer is woken by, from its page
/// ([device], /api/devices/{id}): the server's own choice (`wake`, which
/// counts the network cards it remembers, so a computer last on Wi-Fi alone
/// is still woken on its wired card), else, from an older server, chosen
/// here from what its agent last reported. The web console's
/// computerWakeTarget (web/src/lib/facts.js) says the same.
(String?, String?) computerWakeAddress(Object? device) {
  if (device is! Map) return (null, null);
  final wake = device['wake'];
  if (wake is Map && (wake['address'] is String || wake['mac'] is String)) {
    return (wake['address'] as String?, wake['mac'] as String?);
  }
  final machine = device['machine'];
  return deviceWakeAddress(machine is Map ? machine['addresses'] : null);
}

/// The address and MAC a computer is woken by, from the networks its agent
/// reported (`addresses` of its machine report), as the server's own
/// choice: the first wired or Wi-Fi IPv4 address, and the MAC on that
/// network, else the first MAC.
(String?, String?) deviceWakeAddress(Object? addresses) {
  final nets = <Map<Object?, Object?>>[
    if (addresses is List)
      for (final n in addresses)
        if (n is Map && (n['kind'] == 'wired' || n['kind'] == 'wifi')) n,
  ];
  bool isV4(Object? a) =>
      a is String && RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(a);
  final on = nets.where((n) => isV4(n['address'])).firstOrNull;
  final address = on?['address'] as String?;
  final mac =
      (on?['mac'] as String?) ??
      nets.map((n) => n['mac']).whereType<String>().firstOrNull;
  return (address, mac);
}

/// Where the server's wake went, for the line under the dialog's body: the
/// router and its interfaces, or the computers that passed it on; empty
/// when the server sent it itself.
String wakeWhere(Map<String, Object?> r) {
  final via = r['via'] as String?;
  if (via != null && via.isNotEmpty) {
    final on = (r['on'] as List?)?.whereType<String>().toList() ?? const [];
    return on.isEmpty ? via : '$via (${on.join(', ')})';
  }
  final through = (r['through'] as List?)?.whereType<String>() ?? const [];
  return through.join('  ');
}

/// The router or computers a server's wake went out through, by name (the
/// web console's WakeFlow reads the same fields).
List<String> wakeThrough(Map<String, Object?> r) {
  final via = r['via'] as String?;
  if (via != null && via.isNotEmpty) return <String>[via];
  return (r['through'] as List?)?.whereType<String>().toList() ??
      const <String>[];
}

/// The lines of a server answer's `log`, if it has any.
List<String> _lines(Object? log) =>
    log is List ? log.whereType<String>().toList() : const <String>[];

/// What the server said it did with one wake, in a few words, for the
/// wake's log (the web console's wakeAnswer says the same).
String describeWakeAnswer(Map<String, Object?> r) {
  List<String> list(String k) =>
      (r[k] as List?)?.whereType<String>().toList() ?? const <String>[];
  if (r['ask'] != null) return "asks for ${r['via'] ?? 'the router'}'s sign-in";
  final via = r['via'] as String?;
  if (via != null && via.isNotEmpty) {
    final on = list('on');
    return on.isEmpty ? 'through $via' : 'through $via on ${on.join(', ')}';
  }
  if (r['unicast'] == true) {
    final to = r['to'] as String?;
    final network = r['network'] as String?;
    if (network != null) {
      return 'to its network ($network) and straight to its address${to == null ? '' : ' ($to)'}';
    }
    return 'straight to its address${to == null ? '' : ' ($to)'}, no broadcast';
  }
  final through = list('through');
  if (through.isNotEmpty) {
    return 'passed on by ${through.join(', ')}'
        '${r['direct'] == true ? ', and from the server' : ''}';
  }
  return r['direct'] == true ? 'from the server' : 'nothing sent';
}
