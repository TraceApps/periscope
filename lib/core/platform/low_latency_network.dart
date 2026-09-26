import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../features/sessions/session_manager.dart';

/// Keeps the phone's Wi-Fi out of power saving while a session is open.
///
/// A dozing radio adds tens to hundreds of milliseconds to each round trip,
/// which makes typing lag, and RDP servers such as KDE's pace their frames
/// by round trip, so it also costs frame rate. Android only honors the lock
/// while Periscope is on screen; other platforms have nothing to do.
class LowLatencyNetwork {
  LowLatencyNetwork({
    required this.sessions,
    @visibleForTesting MethodChannel? channel,
    @visibleForTesting bool? enabled,
  }) : _channel = channel ?? const MethodChannel('app.periscope/network'),
       _enabled = enabled ?? (!kIsWeb && Platform.isAndroid);

  final SessionManager sessions;
  final MethodChannel _channel;
  final bool _enabled;
  bool _on = false;

  void start() {
    if (!_enabled) return;
    sessions.addListener(_update);
    _update();
  }

  void dispose() => sessions.removeListener(_update);

  void _update() {
    final on = sessions.sessions.isNotEmpty;
    if (on == _on) return;
    _on = on;
    _channel.invokeMethod<void>('lowLatency', on).catchError((Object _) {});
  }
}
