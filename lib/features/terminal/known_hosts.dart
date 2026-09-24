import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/storage/json_file.dart';

/// Remembers which server identity we have accepted for each endpoint: SSH
/// host keys, and (in a separate file) RDP certificate fingerprints.
///
/// This is what makes SSH meaningful. `dartssh2` accepts any key unless told
/// otherwise, so without this the connection is encrypted but unauthenticated
/// and a machine-in-the-middle is undetectable.
class KnownHosts {
  KnownHosts({
    @visibleForTesting this.directoryOverride,
    this.fileName = 'known_hosts.json',
  });

  /// RDP certificates live apart from SSH keys: the same host:port never
  /// serves both, but mixing them would make either file harder to audit.
  factory KnownHosts.certificates({Directory? directoryOverride}) => KnownHosts(
    directoryOverride: directoryOverride,
    fileName: 'known_certificates.json',
  );

  final String fileName;

  @visibleForTesting
  final Directory? directoryOverride;

  Map<String, String> _entries = <String, String>{};
  late final JsonFile _json = JsonFile(_file);

  Future<File> _file() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$fileName');
  }

  /// Reads the file afresh. Several screens hold their own instance, so a
  /// cached copy would miss identities accepted or forgotten elsewhere.
  Future<void> load() async {
    try {
      final raw = await _json.read();
      _entries = raw is Map
          ? raw.map((k, v) => MapEntry('$k', '$v'))
          : <String, String>{};
    } catch (_) {
      // A damaged file must not silently downgrade us to trusting everything.
      // Starting empty means every host is treated as unknown, which prompts.
      _entries = <String, String>{};
      await _json.setAside();
    }
  }

  /// Every endpoint and the fingerprint accepted for it.
  Map<String, String> get entries => Map<String, String>.unmodifiable(_entries);

  /// The fingerprint previously accepted for [endpoint], or null if unknown.
  String? fingerprintFor(String endpoint) => _entries[endpoint];

  Future<void> trust(String endpoint, String fingerprint) async {
    // Merged into what is on disk now, not this instance's older copy, so
    // two screens trusting two hosts cannot drop each other's entry.
    await load();
    _entries = <String, String>{..._entries, endpoint: fingerprint};
    await _json.write(() => _entries);
  }

  /// Adds identities from a backup; one already here for the same endpoint
  /// is replaced.
  Future<void> trustAll(Map<String, String> entries) async {
    if (entries.isEmpty) return;
    await load();
    _entries = <String, String>{..._entries, ...entries};
    await _json.write(() => _entries);
  }

  Future<void> forget(String endpoint) async {
    await load();
    _entries = <String, String>{..._entries}..remove(endpoint);
    await _json.write(() => _entries);
  }
}
