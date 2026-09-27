import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// On Linux, Periscope's app ID was `app.periscope.periscope` (the name
/// Flutter gave the project) until dev05, and is `app.periscope.remote` now,
/// as on Android. The ID names the folder its hosts and settings live in and
/// the keychain entry its passwords and keys live in, so this carries both
/// over, once, before anything is loaded.
///
/// It only copies: the old folder and keychain entry are left as they were,
/// so nothing is lost whatever happens. Files come across only while the new
/// folder has none of its own; saved values only where the new store has no
/// value of its own.
Future<void> migrateLegacyAppId({
  @visibleForTesting Directory? newDirectory,
  @visibleForTesting Directory? oldDirectory,
  @visibleForTesting Future<String?> Function()? legacySecrets,
  @visibleForTesting FlutterSecureStorage? storage,
}) async {
  if (!Platform.isLinux && newDirectory == null) return;
  try {
    final newDir = newDirectory ?? await getApplicationSupportDirectory();
    final marker = File(
      '${newDir.path}/.carried-over-from-app.periscope.periscope',
    );
    if (marker.existsSync()) return;
    final oldDir = oldDirectory ?? _legacyDirectory();

    if (oldDir != null && oldDir.existsSync() && _isEmpty(newDir)) {
      await _copy(oldDir, newDir);
    }

    final json = await (legacySecrets ?? _legacySecrets)();
    if (json != null && json.isNotEmpty) {
      final values = jsonDecode(json);
      if (values is Map) {
        final store = storage ?? const FlutterSecureStorage();
        for (final MapEntry(:key, :value) in values.entries) {
          if (key is! String || value is! String) continue;
          if (await store.read(key: key) != null) continue;
          await store.write(key: key, value: value);
        }
      }
    }

    newDir.createSync(recursive: true);
    marker.writeAsStringSync('${DateTime.now().toIso8601String()}\n');
  } catch (e) {
    // Tried again next launch; the old data is untouched meanwhile.
    debugPrint('Carrying over app.periscope.periscope data failed: $e');
  }
}

Directory? _legacyDirectory() {
  final env = Platform.environment;
  final home = env['HOME'];
  final data = (env['XDG_DATA_HOME']?.isNotEmpty ?? false)
      ? env['XDG_DATA_HOME']!
      : home == null
      ? null
      : '$home/.local/share';
  return data == null ? null : Directory('$data/app.periscope.periscope');
}

bool _isEmpty(Directory dir) =>
    !dir.existsSync() ||
    dir.listSync().every((e) => e.path.split('/').last.startsWith('.'));

Future<void> _copy(Directory from, Directory to) async {
  to.createSync(recursive: true);
  for (final entity in from.listSync(followLinks: false)) {
    final name = entity.path.split('/').last;
    final target = '${to.path}/$name';
    if (entity is Directory) {
      await _copy(entity, Directory(target));
    } else if (entity is File && !File(target).existsSync()) {
      await entity.copy(target);
    }
  }
}

Future<String?> _legacySecrets() =>
    const MethodChannel('app.periscope/legacy').invokeMethod<String>('secrets');
