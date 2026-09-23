import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Remembers which host key we have accepted for each endpoint.
///
/// This is what makes SSH meaningful. `dartssh2` accepts any key unless told
/// otherwise, so without this the connection is encrypted but unauthenticated
/// and a machine-in-the-middle is undetectable.
class KnownHosts {
  KnownHosts({@visibleForTesting this.directoryOverride});

  static const _fileName = 'known_hosts.json';

  @visibleForTesting
  final Directory? directoryOverride;

  Map<String, String> _entries = <String, String>{};
  bool _loaded = false;

  Future<File> _file() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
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
