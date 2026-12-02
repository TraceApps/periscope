import 'package:flutter/foundation.dart';

import '../lock/app_lock.dart';

/// Input a session takes straight from the system: a captured mouse's
/// movement and Windows' system keys (see SystemKeyCapture). It never goes
/// through Flutter's own pointer and key handling, so the app lock would
/// neither see it as input (and lock in the middle of work) nor stop it
/// (and it would still drive the computer behind the lock screen).
///
/// Each such event asks [take] first. When the app locks, [release] runs:
/// the session lets the mouse go and gives the system keys back, and they
/// stay with this computer after unlocking until the person takes them
/// again (captures the mouse, clicks the desktop).
class CapturedInput {
  CapturedInput({required this.release, AppLock? lock})
    : _lock = lock ?? AppLock.current {
    _lock?.addListener(_changed);
  }

  final AppLock? _lock;
  final VoidCallback release;
  bool _wasLocked = false;

  /// A captured event came: input, as far as the idle lock goes. Whether
  /// it may go on to the computer: never while the app is locked.
  bool take() {
    final lock = _lock;
    if (lock == null) return true;
    if (lock.locked) return false;
    lock.noteInput();
    return true;
  }

  void _changed() {
    final locked = _lock?.locked ?? false;
    if (locked && !_wasLocked) release();
    _wasLocked = locked;
  }

  void dispose() => _lock?.removeListener(_changed);
}
