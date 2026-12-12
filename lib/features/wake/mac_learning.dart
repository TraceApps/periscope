import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/widgets.dart';

import '../../app/app_scope.dart';
import '../discovery/network_scan.dart';
import '../hosts/model/host.dart';
import '../terminal/known_hosts.dart';
import '../terminal/ssh_client_service.dart';
import '../terminal/ssh_connect_flow.dart';
import 'mac_finder.dart';
import 'mac_lookup.dart';
import '../hosts/model/same_machine.dart';

/// Hosts already looked for this run, so a machine that cannot be found
/// is not asked about again every time the host list refreshes.
final Set<String> _tried = <String>{};

/// Looks for [host]'s MAC address without asking the user anything, and
/// saves it when found. Returns the host as saved, or null when nothing was
/// learned.
///
/// In order: another saved host for the same machine that already knows it;
/// what [MacFinder] can learn from here; then saved SSH hosts that can be
/// reached with stored credentials and an already-trusted host key, which
/// never asks anything (see [macRelayCandidates]).
Future<Host?> learnMacQuietly(
  AppScope scope,
  Host host, {
  MacFinder finder = const MacFinder(),
}) async {
  // Tests: no lookups or SSH sign-ins on the real network.
  if (NetworkScanner.isOffline || host.canWake) return null;
  final key = '${host.id}@${host.address}';
  if (!_tried.add(key)) return null;
  debugPrint('MAC ${host.label}: looking for it (${host.address})');
  final mac =
      macFromSameMachine(scope.hosts.hosts, host, key: await trustedKeys()) ??
      await finder.find(host) ??
      await _askRelays(scope, host, finder);
  debugPrint('MAC ${host.label}: ${mac ?? 'not found'}');
  if (mac == null) return null;
  final current = scope.hosts.hosts.where((h) => h.id == host.id).firstOrNull;
  if (current == null || current.canWake) return null;
  final updated = current.copyWith(macAddress: mac);
  await scope.hosts.update(updated);
  await shareMacWithSameMachine(scope, updated);
  return updated;
}

/// A MAC another saved host for the same machine already has: one machine
/// often has several entries (RDP and SSH, or one per screen). Not from
/// another machine at the same address (sameMachine).
@visibleForTesting
String? macFromSameMachine(
  List<Host> hosts,
  Host host, {
  TrustedKey key = noKeys,
}) {
  for (final h in hosts) {
    if (h.id != host.id && h.canWake && sameMachine(hosts, host, h, key: key)) {
      return h.macAddress;
    }
  }
  return null;
}

/// Gives [host]'s MAC to the other saved hosts for the same machine that
/// have none yet, with its Wake Through relay when they have none either:
/// the same machine wakes the same way.
Future<void> shareMacWithSameMachine(AppScope scope, Host host) async {
  final mac = host.macAddress;
  if (mac == null || mac.isEmpty) return;
  final hosts = scope.hosts.hosts.toList();
  final key = await trustedKeys();
  for (final h in hosts) {
    // Not to another machine at the same address (sameMachine).
    if (h.id != host.id && !h.canWake && sameMachine(hosts, host, h, key: key)) {
      await scope.hosts.update(
        h.copyWith(macAddress: mac, wakeViaId: h.wakeViaId ?? host.wakeViaId),
      );
    }
  }
}

/// The saved SSH hosts worth asking about [host]'s MAC, best first: its
/// Wake Through relay, the machine itself (which can read its own), then
/// machines on the same /24 as [ip], such as its router. Hosts reached
/// through a jump host are left out; they cannot be opened quietly.
@visibleForTesting
List<Host> macRelayCandidates(List<Host> hosts, Host host, String? ip) {
  final address = host.address.trim().toLowerCase();
  final prefix = ip?.substring(0, ip.lastIndexOf('.') + 1);
  final relay = hosts.where((h) => h.id == host.wakeViaId).firstOrNull;
  final ssh = hosts.where(
    (h) =>
        h.protocol == Protocol.ssh &&
        h.id != host.id &&
        h.id != relay?.id &&
        h.jumpHostId == null,
  );
  return <Host>[
    ?relay,
    ...ssh.where((h) => h.address.trim().toLowerCase() == address),
    if (prefix != null && isLanAddress(ip!))
      ...ssh.where(
        (h) =>
            h.address.trim().toLowerCase() != address &&
            h.address.startsWith(prefix) &&
            InternetAddress.tryParse(h.address) != null,
      ),
  ].take(3).toList();
}

Future<String?> _askRelays(AppScope scope, Host host, MacFinder finder) async {
  final ip =
      InternetAddress.tryParse(host.address)?.address ??
      await _resolve(host.address);
  final address = host.address.trim().toLowerCase();
  final relays = macRelayCandidates(scope.hosts.hosts, host, ip);
  debugPrint(
    'MAC ${host.label}: asking ${relays.isEmpty ? 'no SSH hosts' : relays.map((r) => r.label).join(', ')}',
  );
  for (final relay in relays) {
    final client = await openSshQuietly(scope, relay);
    if (client == null) continue;
    try {
      final mac = relay.address.trim().toLowerCase() == address
          ? await macOverSsh(client)
          : await finder.through(host, client);
      if (mac != null) return mac;
    } finally {
      client.close();
    }
  }
  return null;
}

Future<String?> _resolve(String name) async {
  try {
    final found = await InternetAddress.lookup(
      name,
      type: InternetAddressType.IPv4,
    ).timeout(const Duration(seconds: 2));
    return found.firstOrNull?.address;
  } catch (_) {
    return null;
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

/// Opens [host] over SSH only if that needs nothing from the user: stored
/// credentials and an already-trusted host key. Null otherwise.
Future<SSHClient?> openSshQuietly(AppScope scope, Host relay) async {
  final username = relay.username;
  if (username == null || username.isEmpty) {
    debugPrint('SSH ${relay.label}: skipped, no username saved');
    return null;
  }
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
        debugPrint(
          'SSH ${relay.label}: not opened quietly (${result.runtimeType})',
        );
        return null;
    }
  } catch (e) {
    debugPrint('SSH ${relay.label}: not opened quietly: $e');
    return null;
  }
}
