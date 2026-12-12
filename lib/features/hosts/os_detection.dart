import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';

import '../../app/app_scope.dart';
import '../discovery/network_scan.dart';
import '../wake/mac_learning.dart';
import 'model/host.dart';
import 'model/host_os.dart';
import '../terminal/ssh_run.dart';
import 'model/same_machine.dart';

/// How long an OS found over SSH stands before it is checked again, for
/// the upgrades and kernel updates that change it.
const Duration _recheckAfter = Duration(days: 7);

/// Hosts already asked about this run, so an unreachable answer isn't
/// retried on every refresh of the host list.
final Set<String> _tried = <String>{};

/// Asks an SSH connection what the machine runs: `os-release`, `uname` and
/// `sw_vers` on anything POSIX, `ver` on Windows.
Future<HostOs?> osOverSsh(SSHClient client) async {
  Future<String?> run(String command) async {
    try {
      final out = await client.runWithin(command, const Duration(seconds: 5));
      return utf8.decode(out, allowMalformed: true);
    } catch (e) {
      debugPrint('OS probe command failed: $e');
      return null;
    }
  }

  final posix = await run(osProbeCommand);
  if (posix != null) debugPrint('OS probe output:\n${_clip(posix)}');
  final os = posix == null ? null : parseOsProbe(posix);
  debugPrint('OS probe result: ${_describe(os)}');
  if (os != null) return os;
  final ver = await run('cmd /c ver');
  final win = ver == null ? null : parseWindowsVer(ver);
  debugPrint('OS Windows ver result: ${_describe(win)}');
  return win;
}

String _describe(HostOs? os) => os == null
    ? 'nothing recognized'
    : '${os.id} "${os.name}" ${os.version ?? ''} (${os.source.name})';

/// The probe's output for the log, without the whole os-release file.
String _clip(String out) {
  final lines = out
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .take(40)
      .map((l) => l.length > 160 ? '${l.substring(0, 160)}...' : l);
  return lines.join('\n');
}

/// The first line an SSH server sends, before any sign-in.
@visibleForTesting
Future<String?> readSshBanner(String address, int port) async {
  Socket? socket;
  try {
    socket = await Socket.connect(
      address,
      port,
      timeout: const Duration(seconds: 2),
    );
    final bytes = <int>[];
    await for (final chunk in socket.timeout(const Duration(seconds: 2))) {
      bytes.addAll(chunk);
      final nl = bytes.indexOf(10);
      if (nl >= 0 || bytes.length > 255) {
        return latin1.decode(bytes.sublist(0, nl < 0 ? bytes.length : nl));
      }
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    socket?.destroy();
  }
}

/// Saves [os] to [host], and to the other saved hosts for the same machine
/// (sameMachine: not across a router's forwarded ports), unless what they
/// have came from a better source.
Future<void> saveHostOs(AppScope scope, Host host, HostOs os) async {
  final hosts = scope.hosts.hosts.toList();
  final key = await trustedKeys();
  for (final h in hosts) {
    if (!sameMachine(hosts, host, h, key: key)) continue;
    final current = h.os;
    if (current != null && !current.supersededBy(os)) {
      debugPrint(
        'OS ${h.label}: kept ${_describe(current)} over ${_describe(os)}',
      );
      continue;
    }
    if (current == os &&
        DateTime.now().difference(current!.checked) < const Duration(days: 1)) {
      continue;
    }
    debugPrint('OS ${h.label}: saved ${_describe(os)}');
    await scope.hosts.update(h.copyWith(os: os));
  }
}

/// Finds out what [host] runs without asking the user anything: over SSH
/// when there is a way in that needs nothing (the host itself, or a saved
/// SSH host for the same machine, with stored credentials and a trusted
/// key), otherwise from the SSH banner on port 22. Quietly does nothing when
/// neither works.
Future<void> learnOsQuietly(AppScope scope, Host host) async {
  // Tests: no sign-in or banner knock on the real network.
  if (NetworkScanner.isOffline) return;
  final known = host.os;
  // A generic "Linux" from uname alone is looked at again: newer detection
  // can tell a router or NAS inside it.
  if (known != null &&
      known.source == OsSource.ssh &&
      known.id != 'linux' &&
      DateTime.now().difference(known.checked) < _recheckAfter) {
    return;
  }
  if (!_tried.add('${host.id}@${host.address}')) return;
  debugPrint(
    'OS ${host.label}: checking (${host.address}), '
    'known ${_describe(known)}',
  );

  // The host itself, or another way into the same machine: not an SSH host
  // at the same address that's another machine behind the same router.
  final hosts = scope.hosts.hosts.toList();
  final key = await trustedKeys();
  final viaSsh = <Host>[
    if (host.protocol.overSsh) host,
    ...hosts.where(
      (h) =>
          h.protocol.overSsh &&
          h.id != host.id &&
          h.jumpHostId == null &&
          sameMachine(hosts, host, h, key: key),
    ),
  ].where((h) => h.jumpHostId == null);
  for (final candidate in viaSsh) {
    final client = await openSshQuietly(scope, candidate);
    if (client == null) {
      debugPrint('OS ${host.label}: could not sign in to ${candidate.label}');
      continue;
    }
    try {
      final os = await osOverSsh(client);
      if (os != null) {
        await saveHostOs(scope, host, os);
        return;
      }
    } finally {
      client.close();
    }
  }

  // Tunneled hosts are not reachable from here directly.
  if (known != null || host.jumpHostId != null) return;
  final sshPort = host.protocol.overSsh ? host.port : 22;
  final banner = await readSshBanner(host.address, sshPort);
  final hint = banner == null ? null : osFromSshBanner(banner);
  debugPrint(
    'OS ${host.label}: SSH banner ${banner ?? 'none'}, ${_describe(hint)}',
  );
  if (hint != null) await saveHostOs(scope, host, hint);
}
