import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Takes the keys the desktop keeps for itself (Alt+Tab, the Windows or
/// Super key, Ctrl+Esc) for a remote desktop session, so they reach the
/// remote rather than switching windows here.
///
/// The window has them only while it has the keyboard: the platform side
/// lets go when the window loses focus and takes them back when it returns
/// (linux/runner/my_application.cc, windows/runner/flutter_window.cpp), so a
/// click on another window always works as usual. On Wayland the compositor
/// may ask once whether to allow it.
///
/// One session at a time has them: the latest [claim] wins, and only its
/// owner's [release] lets go.
///
/// On Linux the keys then arrive as ordinary key events. On Windows they
/// can't (Flutter there checks modifiers against Windows' own record of
/// them, which never saw a key taken from Windows, and would let go of it
/// at once), so the platform side names each one, pressed or released, and
/// the claiming session's [onKey] sends it.
class SystemKeyCapture extends ValueNotifier<bool> {
  SystemKeyCapture._() : super(false);

  static final SystemKeyCapture instance = SystemKeyCapture._();

  /// Computers only: a phone's Home and Recents stay the phone's.
  static bool get supported =>
      !kIsWeb && (Platform.isLinux || Platform.isWindows);

  static const MethodChannel _channel = MethodChannel('app.periscope/keyboard');

  Object? _owner;
  void Function(String key, bool down)? _onKey;
  bool _listening = false;

  /// Takes the keys for [owner]; on Windows each arrives at [onKey] by
  /// Flutter's name for it (`metaLeft`, `tab`, ...).
  Future<void> claim(
    Object owner, {
    void Function(String key, bool down)? onKey,
  }) async {
    _owner = owner;
    _onKey = onKey;
    if (!_listening && supported) {
      _listening = true;
      _channel.setMethodCallHandler(_fromPlatform);
    }
    await _set(true);
  }

  Future<void> release(Object owner) async {
    if (!identical(_owner, owner)) return;
    _owner = null;
    await _set(false);
    // After the platform side has sent the releases of anything still held.
    _onKey = null;
  }

  Future<void> _fromPlatform(MethodCall call) async {
    if (call.method != 'key') return;
    final args = call.arguments;
    if (args is! Map) return;
    final key = args['key'];
    final down = args['down'];
    if (key is String && down is bool) _onKey?.call(key, down);
  }

  Future<void> _set(bool on) async {
    if (!supported || on == value) return;
    value = on;
    try {
      await _channel.invokeMethod<bool>('capture', on);
    } catch (_) {
      // Not wired on this platform; the keys stay where they were.
    }
  }
}

/// The key event a system key taken on Windows stands for: [name] as the
/// platform side names it (Flutter's own names), pressed, held ([repeat]) or
/// released. Null for a name it doesn't know.
KeyEvent? systemKeyEvent(
  String name, {
  required bool down,
  bool repeat = false,
  Duration timeStamp = Duration.zero,
}) {
  final keys = _systemKeys[name];
  if (keys == null) return null;
  final (physical, logical) = keys;
  if (!down) {
    return KeyUpEvent(
      physicalKey: physical,
      logicalKey: logical,
      timeStamp: timeStamp,
    );
  }
  if (repeat) {
    return KeyRepeatEvent(
      physicalKey: physical,
      logicalKey: logical,
      timeStamp: timeStamp,
    );
  }
  return KeyDownEvent(
    physicalKey: physical,
    logicalKey: logical,
    character: name == 'space' ? ' ' : null,
    timeStamp: timeStamp,
  );
}

const Map<String, (PhysicalKeyboardKey, LogicalKeyboardKey)> _systemKeys =
    <String, (PhysicalKeyboardKey, LogicalKeyboardKey)>{
      'metaLeft': (PhysicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaLeft),
      'metaRight': (
        PhysicalKeyboardKey.metaRight,
        LogicalKeyboardKey.metaRight,
      ),
      'tab': (PhysicalKeyboardKey.tab, LogicalKeyboardKey.tab),
      'escape': (PhysicalKeyboardKey.escape, LogicalKeyboardKey.escape),
      'space': (PhysicalKeyboardKey.space, LogicalKeyboardKey.space),
      'f4': (PhysicalKeyboardKey.f4, LogicalKeyboardKey.f4),
    };
