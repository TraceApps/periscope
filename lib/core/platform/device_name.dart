import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What this device is called, for a computer to show when it asks about
/// it ("Pair “Jay's Pixel”?"): the name set in the phone's settings, else
/// its model; a computer's host name elsewhere.
Future<String> deviceName() async {
  if (!kIsWeb && Platform.isAndroid) {
    try {
      final name = await const MethodChannel('app.periscope/device')
          .invokeMethod<String>('name');
      if (name != null && name.trim().isNotEmpty) return name.trim();
    } catch (_) {}
    return 'Android';
  }
  if (kIsWeb) return 'Browser';
  final host = Platform.localHostname;
  return host.isEmpty ? Platform.operatingSystem : host;
}
