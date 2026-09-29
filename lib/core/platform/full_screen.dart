import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

import 'monitor_span.dart';

/// Whether the window fills the screen. Desktop only: a phone has immersive
/// mode instead, which [SessionChrome] handles.
///
/// Toggled with F11 or Ctrl+Alt+Enter. Both are caught before focus sees
/// them, so a remote desktop or terminal with the keyboard does not swallow
/// the way back out.
class FullScreen extends ValueNotifier<bool> {
  FullScreen._() : super(false);

  static final FullScreen instance = FullScreen._();

  static bool get supported =>
      !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);

  bool _installed = false;

  /// Sets up the window plugin and the shortcut. Call once, before runApp.
  Future<void> install() async {
    if (!supported || _installed) return;
    _installed = true;
    await windowManager.ensureInitialized();
    // Windows' own title bar gives way to Periscope's (WindowFrame); the
    // Linux runner leaves GTK's off itself.
    if (Platform.isWindows) {
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    }
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
  }

  /// Whether the window spans every monitor (an RDP session across all of
  /// them) rather than filling one. Everything else takes it as full
  /// screen; leaving full screen puts the window back.
  bool get spanning => _spanning;
  bool _spanning = false;

  Future<void> span(SpanLayout layout) async {
    if (!_installed || _spanning) return;
    if (value) {
      value = false;
      try {
        await windowManager.setFullScreen(false);
      } catch (_) {}
    }
    await MonitorSpan.instance.span(layout);
    _spanning = true;
    value = true;
  }

  Future<void> set(bool on) async {
    if (!_installed || on == value) return;
    if (_spanning && !on) {
      _spanning = false;
      value = false;
      await MonitorSpan.instance.unspan();
      return;
    }
    value = on;
    try {
      await windowManager.setFullScreen(on);
    } catch (_) {
      value = !on;
    }
  }

  Future<void> toggle() => set(!value);

  KeyEventResult _onKey(KeyEvent event) {
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    final hit =
        key == LogicalKeyboardKey.f11 ||
        (key == LogicalKeyboardKey.enter &&
            keyboard.isControlPressed &&
            keyboard.isAltPressed);
    if (!hit) return KeyEventResult.ignored;
    // Act on the press; swallow the release and repeats too, so neither
    // reaches the remote side on its own.
    if (event is KeyDownEvent) toggle();
    return KeyEventResult.handled;
  }
}
