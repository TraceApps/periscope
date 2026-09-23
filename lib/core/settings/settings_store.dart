import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// App preferences, kept beside the host list as plain JSON.
///
/// Small enough that a file beats a database, and readable so a setting can be
/// corrected by hand if a bad value ever wedges the UI.
class SettingsStore extends ChangeNotifier {
  SettingsStore({@visibleForTesting this.directoryOverride});

  static const _fileName = 'settings.json';

  @visibleForTesting
  final Directory? directoryOverride;

  ThemeMode _themeMode = ThemeMode.system;
  bool _probeOnLaunch = true;
  bool _confirmBeforeWake = false;
  bool _loaded = false;

  ThemeMode get themeMode => _themeMode;
  bool get probeOnLaunch => _probeOnLaunch;
  bool get confirmBeforeWake => _confirmBeforeWake;
  bool get isLoaded => _loaded;

  Future<File> _file() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<void> load() async {
    try {
      final file = await _file();
      if (file.existsSync()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map<String, Object?>) {
          _themeMode = switch (raw['themeMode']) {
            'light' => ThemeMode.light,
            'dark' => ThemeMode.dark,
            _ => ThemeMode.system,
          };
          _probeOnLaunch = raw['probeOnLaunch'] as bool? ?? true;
          _confirmBeforeWake = raw['confirmBeforeWake'] as bool? ?? false;
        }
      }
    } catch (_) {
      // Defaults are always usable, so a damaged file is not worth failing over.
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  Future<void> _persist() async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      jsonEncode(<String, Object?>{
        'themeMode': _themeMode.name,
        'probeOnLaunch': _probeOnLaunch,
        'confirmBeforeWake': _confirmBeforeWake,
      }),
      flush: true,
    );
    await tmp.rename(file.path);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    await _persist();
  }

  Future<void> setProbeOnLaunch(bool value) async {
    if (value == _probeOnLaunch) return;
    _probeOnLaunch = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setConfirmBeforeWake(bool value) async {
    if (value == _confirmBeforeWake) return;
    _confirmBeforeWake = value;
    notifyListeners();
    await _persist();
  }
}
