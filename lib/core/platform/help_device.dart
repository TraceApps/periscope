import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Get Help's side on the device itself (Android): sharing the screen
/// (MediaProjection into the hardware encoder, HelpCapture.kt) and carrying
/// out the helper's taps and typing (an accessibility service the person
/// turns on, HelpControl.kt). The help session in Rust gets the encoded
/// picture straight from Kotlin; this only starts and stops it and passes
/// gestures down.
class HelpDevice {
  HelpDevice._();

  @visibleForTesting
  static MethodChannel channel = const MethodChannel('app.periscope/help');

  /// Only Android shares its screen this way.
  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// Called when sharing stopped from outside the app (the system's own
  /// Stop sharing, or the notification's Stop).
  static void onCaptureStopped(VoidCallback? stopped) {
    channel.setMethodCallHandler(
      stopped == null
          ? null
          : (call) async {
              if (call.method == 'captureStopped') stopped();
            },
    );
  }

  /// The device's model, Android version and full screen size.
  static Future<Map<String, Object?>> device() async =>
      (await channel.invokeMapMethod<String, Object?>('device')) ??
      const <String, Object?>{};

  /// Whether the person has turned on control in Settings > Accessibility.
  static Future<bool> controlEnabled() async =>
      await channel.invokeMethod<bool>('controlEnabled') ?? false;

  /// Whether a call is on that Android won't let control be turned on
  /// during (Android 16 and later).
  static Future<bool> callBlocksControl() async =>
      await channel.invokeMethod<bool>('callBlocksControl') ?? false;

  static Future<void> openControlSettings() =>
      channel.invokeMethod<void>('openControlSettings');

  /// Asks Android for the screen (its own prompt), then shares it, with the
  /// notification saying [title] and [text] and a [stop] button. Whether
  /// the person agreed.
  static Future<bool> startCapture({
    required String title,
    required String text,
    required String stop,
  }) async =>
      await channel.invokeMethod<bool>('startCapture', <String, Object?>{
        'title': title,
        'text': text,
        'stop': stop,
      }) ??
      false;

  static Future<void> stopCapture() => channel.invokeMethod<void>('stopCapture');

  /// [path] (a file the helper sent) put in Downloads: {uri, name} there,
  /// or null if it couldn't be.
  static Future<Map<String, String>?> saveDownload(String path) async {
    final saved = await channel.invokeMapMethod<String, String>('saveDownload', <String, Object?>{'path': path});
    return saved;
  }

  /// Opens a saved file ([uri] from [saveDownload]) with an app that takes
  /// it; whether one did.
  static Future<bool> openFile(String uri, String name) async =>
      await channel.invokeMethod<bool>('openFile', <String, Object?>{'uri': uri, 'name': name}) ?? false;

  /// Files the person picks, copied into [dest]: their names there.
  static Future<List<String>> pickFiles(String dest) async =>
      (await channel.invokeListMethod<String>('pickFiles', <String, Object?>{'dest': dest})) ?? const <String>[];

  /// The device's sound shared with the helper (what apps play, never the
  /// microphone or a call), Android 10 and later; asks for the permission
  /// first. Whether it is.
  static Future<bool> startSound() async {
    final allowed = await const MethodChannel('app.periscope/permissions').invokeMethod<bool>('microphone') ?? false;
    if (!allowed) return false;
    return await channel.invokeMethod<bool>('startSound') ?? false;
  }

  static Future<void> stopSound() => channel.invokeMethod<void>('stopSound');

  /// Whether the helper's pointing can be shown on the screen: control on
  /// (its service draws it), or Display Over Other Apps allowed.
  static Future<bool> canPoint() async => await channel.invokeMethod<bool>('canPoint') ?? false;

  /// Android's Display Over Other Apps setting for Periscope.
  static Future<void> openPointSettings() => channel.invokeMethod<void>('openPointSettings');

  /// A circle shown at [x], [y] (fractions of the screen) for a moment.
  static Future<void> point(double x, double y) =>
      channel.invokeMethod<void>('point', <String, Object?>{'x': x, 'y': y});

  /// The app put behind (Back while helping), the session kept.
  static Future<void> toBack() => channel.invokeMethod<void>('toBack');

  /// Carries out one of the helper's gestures; whether it could.
  static Future<bool> gesture(Map<String, Object?> g) async =>
      await channel.invokeMethod<bool>('gesture', g) ?? false;
}
