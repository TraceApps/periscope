import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A session shrunk to a small window that stays in sight while you use
/// other apps. Watch-only: back at full size, the session takes input again.
///
/// Android has picture-in-picture of its own: leaving the app with a live
/// session in front shrinks it into a floating window (Settings can turn
/// that off), with Disconnect among its buttons. Windows and Linux have no
/// such thing, so the window itself becomes small, borderless and on top
/// ("float" on the runners' monitors channel; on KDE Plasma a KWin script
/// keeps it on top, as a Wayland app can't).
class PictureInPicture extends ValueNotifier<bool> {
  PictureInPicture._() : super(false);

  static final PictureInPicture instance = PictureInPicture._();

  static const MethodChannel _android = MethodChannel('app.periscope/pip');
  static const MethodChannel _desktop = MethodChannel('app.periscope/monitors');

  static bool get _isDesktop =>
      !kIsWeb && (Platform.isLinux || Platform.isWindows);
  static bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  /// Called for Android's Disconnect button on the small window.
  VoidCallback? onDisconnect;

  bool _installed = false;
  bool? _supported;

  /// Listens for Android entering and leaving it. Call once, before runApp.
  void install() {
    if (_installed || !_isAndroid) return;
    _installed = true;
    _android.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'changed':
          value = call.arguments == true;
        case 'disconnect':
          onDisconnect?.call();
      }
    });
  }

  Future<bool> get supported async {
    if (_isDesktop) return true;
    if (!_isAndroid) return false;
    return _supported ??= await () async {
      try {
        return await _android.invokeMethod<bool>('supported') ?? false;
      } catch (_) {
        return false;
      }
    }();
  }

  /// Android: whether leaving the app now shrinks the session in front into
  /// picture-in-picture, and the shape its window takes. Off whenever no
  /// live session is in front.
  Future<void> offer(bool on, {int width = 16, int height = 9}) async {
    if (!_isAndroid) return;
    try {
      await _android.invokeMethod<void>('setAuto', <String, Object>{
        'enabled': on,
        'width': width,
        'height': height,
      });
    } catch (_) {}
  }

  /// Shrinks now, to the remote desktop's shape.
  Future<void> enter({required int width, required int height}) async {
    if (value) return;
    if (_isAndroid) {
      try {
        await _android.invokeMethod<bool>('enter');
      } catch (_) {}
      // Android says when it's in, through 'changed'.
      return;
    }
    if (!_isDesktop) return;
    final size = miniSize(width, height);
    try {
      await _desktop.invokeMethod<void>('float', <String, int>{
        'width': size.width,
        'height': size.height,
      });
      value = true;
    } catch (_) {}
  }

  /// Back to full size (Windows and Linux; on Android the system's own
  /// button does it).
  Future<void> exit() async {
    if (!value || !_isDesktop) return;
    value = false;
    try {
      await _desktop.invokeMethod<void>('unfloat');
    } catch (_) {}
  }

  /// The small window's size in logical pixels: 480 wide at the desktop's
  /// shape, kept between a letterbox and a square.
  @visibleForTesting
  static ({int width, int height}) miniSize(int width, int height) {
    const w = 480;
    final aspect = (width <= 0 || height <= 0) ? 16 / 9 : width / height;
    final h = (w / aspect.clamp(1.0, 3.6)).round();
    return (width: w, height: h);
  }
}
