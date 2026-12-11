import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';

import '../hosts/model/host.dart';
import '../terminal/ssh_connect_flow.dart';
import 'port_forward.dart';
import '../../l10n/l10n.dart';

/// Keeps port forwards running while the app is open, whichever screen is
/// showing, so a forward can be started and then used from a browser.
///
/// One SSH connection per host carries all of that host's forwards, and is
/// closed when the last of them stops.
class TunnelManager extends ChangeNotifier {
  final Map<String, SSHClient> _clients = <String, SSHClient>{};
  final Map<String, Map<PortForward, ActiveForward>> _active =
      <String, Map<PortForward, ActiveForward>>{};

  ActiveForward? active(Host host, PortForward forward) =>
      _active[host.id]?[forward];

  int activeCount(Host host) => _active[host.id]?.length ?? 0;

  /// The labels of hosts with forwards running.
  Iterable<String> get hostLabels => _labels.entries
      .where((e) => _active[e.key]?.isNotEmpty ?? false)
      .map((e) => e.value);

  final Map<String, String> _labels = <String, String>{};

  /// Stops every forward on every host.
  Future<void> stopEverything() async {
    for (final id in _active.keys.toList()) {
      for (final f in (_active[id]?.keys.toList() ?? const <PortForward>[])) {
        final running = _active[id]?.remove(f);
        running?.removeListener(notifyListeners);
        await running?.close();
      }
      _closeIfIdle(id);
    }
    notifyListeners();
  }

  /// Starts [forward], connecting to [host] first if needed. Returns an
  /// error to show, or null on success.
  Future<String?> start(
    BuildContext context,
    Host host,
    PortForward forward,
  ) async {
    if (active(host, forward) != null) return null;
    var client = _clients[host.id];
    if (client == null || client.isClosed) {
      client = await openSshClient(context, host);
      if (client == null) return tr.tunnelsNotConnected(host.label);
      _clients[host.id] = client;
      // A dropped connection takes its forwards with it; reflect that.
      unawaited(
        client.done
            .catchError((Object _) {})
            .whenComplete(() => _lost(host.id)),
      );
    }
    try {
      final running = await ActiveForward.start(client, forward);
      running.addListener(notifyListeners);
      (_active[host.id] ??= <PortForward, ActiveForward>{})[forward] = running;
      _labels[host.id] = host.label;
      notifyListeners();
      return null;
    } on RemoteListenRefused catch (e) {
      _closeIfIdle(host.id);
      return tr.tunnelsServerRefused('${e.port}');
    } on SocketException catch (e) {
      _closeIfIdle(host.id);
      // Almost always "address already in use": something else has the port.
      final reason = e.osError?.message ?? e.message;
      return tr.tunnelsListenFailed('${forward.listenPort}', reason);
    } catch (e) {
      _closeIfIdle(host.id);
      return '$e';
    }
  }

  Future<void> stop(Host host, PortForward forward) async {
    final running = _active[host.id]?.remove(forward);
    if (running == null) return;
    running.removeListener(notifyListeners);
    await running.close();
    _closeIfIdle(host.id);
    notifyListeners();
  }

  Future<void> stopAll(Host host) async {
    for (final f
        in (_active[host.id]?.keys.toList() ?? const <PortForward>[])) {
      await stop(host, f);
    }
  }

  void _closeIfIdle(String hostId) {
    if ((_active[hostId]?.isNotEmpty ?? false)) return;
    _active.remove(hostId);
    _clients.remove(hostId)?.close();
  }

  void _lost(String hostId) {
    final forwards = _active.remove(hostId);
    _clients.remove(hostId);
    if (forwards == null) return;
    for (final f in forwards.values) {
      f.removeListener(notifyListeners);
      unawaited(f.close());
    }
    notifyListeners();
  }

  @override
  void dispose() {
    for (final id in _clients.keys.toList()) {
      final client = _clients[id];
      _lost(id);
      client?.close();
    }
    super.dispose();
  }
}
