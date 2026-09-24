import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/widgets.dart';

import '../../app/app_scope.dart';
import '../hosts/model/host.dart';
import '../terminal/known_hosts.dart';
import '../terminal/ssh_client_service.dart';
import '../terminal/ssh_connect_flow.dart';
import 'mac_finder.dart';

/// Hosts already looked for this run, so a machine that cannot be found
/// is not asked about again every time the host list refreshes.
final Set<String> _tried = <String>{};

/// Looks for [host]'s MAC address without asking the user anything, and
/// saves it when found. Returns the host as saved, or null when nothing was
/// learned. Its Wake Through relay is used only if it can be reached with
/// stored credentials and an already-trusted host key.
Future<Host?> learnMacQuietly(
  AppScope scope,
  Host host, {
  MacFinder finder = const MacFinder(),
}) async {
  if (host.canWake) return null;
  final key = '${host.id}@${host.address}';
  if (!_tried.add(key)) return null;
  final relay = _relayOf(scope, host);
  final client = relay == null ? null : await _openQuietly(scope, relay);
  try {
    final mac = await finder.find(host, relay: client);
    if (mac == null) return null;
    final current =
        scope.hosts.hosts.where((h) => h.id == host.id).firstOrNull;
    if (current == null || current.canWake) return null;
    final updated = current.copyWith(macAddress: mac);
    await scope.hosts.update(updated);
    return updated;
  } finally {
    client?.close();
  }
}

/// Looks for [host]'s MAC address because the user asked: through [relay]
/// too, when given, connecting to it the usual way (which may ask for a
/// password or to trust its key). Does not save it.
Future<String?> findMacFor(
  BuildContext context,
  Host host, {
  Host? relay,
  MacFinder finder = const MacFinder(),
}) async {
  final client = relay == null ? null : await openSshClient(context, relay);
  try {
    return await finder.find(host, relay: client);
  } finally {
    client?.close();
  }
}

Host? _relayOf(AppScope scope, Host host) {
  final id = host.wakeViaId;
  if (id == null) return null;
  return scope.hosts.hosts.where((h) => h.id == id).firstOrNull;
}

Future<SSHClient?> _openQuietly(AppScope scope, Host relay) async {
  final username = relay.username;
  if (username == null || username.isEmpty) return null;
  try {
    final result = await const SshClientService().openClient(
      host: relay.address,
      port: relay.port,
      username: username,
      knownHosts: KnownHosts(),
      password: await scope.vault.password(relay.id),
      identities: await scope.keys.identities(relay.sshKeyId),
    );
    switch (result) {
      case SshClientOpen(:final client):
        return client;
      case SshConnected(:final client, :final shell):
        shell.close();
        return client;
      default:
        return null;
    }
  } catch (_) {
    return null;
  }
}
