import 'package:flutter/foundation.dart';

import 'session_input.dart';

typedef KeySender = void Function(RemoteKey key, {required bool down});

enum LatchState { off, once, locked }

/// Sticky modifier keys for touch, where there is no way to hold Ctrl while
/// pressing something else.
///
/// Tapping a modifier cycles off, once, locked. A latched modifier is held
/// down on the remote for real, so it combines with anything that follows:
/// a key from the bar, a character from the soft keyboard, or a tap on the
/// desktop (Ctrl+click, Shift+click). A "once" modifier lets go after the
/// next key or click; a locked one stays until tapped again.
class ModifierLatch extends ChangeNotifier {
  ModifierLatch([this._send]);

  KeySender? _send;

  /// Where key presses go. Changing it lets go of everything on the old one.
  set sender(KeySender? value) {
    clear();
    _send = value;
  }

  static const List<RemoteKey> modifiers = <RemoteKey>[
    RemoteKey.control,
    RemoteKey.alt,
    RemoteKey.shift,
    RemoteKey.meta,
  ];

  final Map<RemoteKey, LatchState> _state = <RemoteKey, LatchState>{
    for (final m in modifiers) m: LatchState.off,
  };

  LatchState stateOf(RemoteKey key) => _state[key] ?? LatchState.off;

  bool get any => _state.values.any((s) => s != LatchState.off);

  /// Modifiers currently held, in the order they were defined.
  List<RemoteKey> get held => modifiers
      .where((m) => _state[m] != LatchState.off)
      .toList(growable: false);

  bool isHeld(RemoteKey key) => stateOf(key) != LatchState.off;

  void cycle(RemoteKey key) {
    final next = switch (stateOf(key)) {
      LatchState.off => LatchState.once,
      LatchState.once => LatchState.locked,
      LatchState.locked => LatchState.off,
    };
    _set(key, next);
  }

  /// Called after any key or click: "once" modifiers have done their job.
  void consumeOnce() {
    for (final m in modifiers) {
      if (_state[m] == LatchState.once) _set(m, LatchState.off, notify: false);
    }
    notifyListeners();
  }

  /// Lets go of everything, for when the session ends or loses focus.
  void clear() {
    for (final m in modifiers) {
      _set(m, LatchState.off, notify: false);
    }
    notifyListeners();
  }

  void _set(RemoteKey key, LatchState next, {bool notify = true}) {
    final was = stateOf(key);
    if (was == next) return;
    _state[key] = next;
    final wasDown = was != LatchState.off;
    final isDown = next != LatchState.off;
    if (wasDown != isDown) _send?.call(key, down: isDown);
    if (notify) notifyListeners();
  }
}
