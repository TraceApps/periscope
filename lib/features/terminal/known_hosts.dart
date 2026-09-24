import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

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
  bool _loaded = false;

  Future<File> _file() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$fileName');
  }

  Future<void> load() async {
    if (_loaded) return;
    try {
      final file = await _file();
      if (file.existsSync()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map) {
          _entries = raw.map((k, v) => MapEntry('$k', '$v'));
        }
      }
    } catch (_) {
      // A damaged file must not silently downgrade us to trusting everything.
      // Starting empty means every host is treated as unknown, which prompts.
      _entries = <String, String>{};
    }
    _loaded = true;
  }

  /// Every endpoint and the fingerprint accepted for it.
  Map<String, String> get entries => Map<String, String>.unmodifiable(_entries);

  /// The fingerprint previously accepted for [endpoint], or null if unknown.
  String? fingerprintFor(String endpoint) => _entries[endpoint];

  Future<void> trust(String endpoint, String fingerprint) async {
    _entries = <String, String>{..._entries, endpoint: fingerprint};
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(_entries), flush: true);
    await tmp.rename(file.path);
  }

  Future<void> forget(String endpoint) async {
    final next = <String, String>{..._entries}..remove(endpoint);
    _entries = next;
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(_entries), flush: true);
    await tmp.rename(file.path);
  }
}
