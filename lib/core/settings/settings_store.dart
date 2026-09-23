import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/session/input/touch_interpreter.dart';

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
  bool _wakeOnConnect = true;
  bool _shareClipboard = true;
  bool _playAudio = true;
  TouchMode _touchMode = TouchMode.trackpad;
  bool _loaded = false;

  ThemeMode get themeMode => _themeMode;
  bool get probeOnLaunch => _probeOnLaunch;
  bool get confirmBeforeWake => _confirmBeforeWake;

  /// Connecting to a sleeping host with a MAC address wakes it first and
  /// waits for it, instead of failing and leaving the user to wake it.
  bool get wakeOnConnect => _wakeOnConnect;

  /// Copying on either side makes the text available on the other.
  bool get shareClipboard => _shareClipboard;

  /// Remote sound plays here. RDP only; VNC has no audio.
  bool get playAudio => _playAudio;

  /// Trackpad by default: a desktop fitted onto a phone makes targets far
  /// smaller than a fingertip, and a relative cursor is how to hit them.
  TouchMode get touchMode => _touchMode;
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
          _wakeOnConnect = raw['wakeOnConnect'] as bool? ?? true;
          _shareClipboard = raw['shareClipboard'] as bool? ?? true;
          _playAudio = raw['playAudio'] as bool? ?? true;
          _touchMode = raw['touchMode'] == 'direct'
              ? TouchMode.direct
              : TouchMode.trackpad;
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
        'wakeOnConnect': _wakeOnConnect,
        'shareClipboard': _shareClipboard,
        'playAudio': _playAudio,
        'touchMode': _touchMode.name,
      }),
      flush: true,
    );
    await tmp.rename(file.path);
  }

  Future<void> setPlayAudio(bool value) async {
    if (value == _playAudio) return;
    _playAudio = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setShareClipboard(bool value) async {
    if (value == _shareClipboard) return;
    _shareClipboard = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setWakeOnConnect(bool value) async {
    if (value == _wakeOnConnect) return;
    _wakeOnConnect = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setTouchMode(TouchMode mode) async {
    if (mode == _touchMode) return;
    _touchMode = mode;
    notifyListeners();
    await _persist();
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
