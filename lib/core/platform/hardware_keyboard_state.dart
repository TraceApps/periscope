import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Whether a hardware keyboard is attached (Android), so the on-screen key
/// bars can step aside for one. Always false elsewhere: a computer's
/// keyboard is a given, and its sessions never show the bars.
class HardwareKeyboardState extends ValueNotifier<bool> {
  HardwareKeyboardState._() : super(false);

  static final HardwareKeyboardState instance = HardwareKeyboardState._();

  /// A separate one, so a test is not held to whatever the singleton did.
  @visibleForTesting
  factory HardwareKeyboardState.forTest() = HardwareKeyboardState._;

  static const _channel = MethodChannel('app.periscope/device');
  bool _started = false;

  /// [android] is only for tests: the channel it talks to exists on Android
  /// alone, so everywhere else this stays false and costs nothing.
  Future<void> start({bool? android}) async {
    final on = android ?? (!kIsWeb && Platform.isAndroid);
    if (_started || !on) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'keyboard') value = call.arguments == true;
    });
    try {
      value = await _channel.invokeMethod<bool>('hasKeyboard') ?? false;
    } catch (_) {}
  }
}
