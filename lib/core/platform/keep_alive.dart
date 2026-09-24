import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../features/sessions/session_manager.dart';
import '../../features/tunnels/tunnel_manager.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_store.dart';

/// Keeps open sessions and port forwards running while Periscope is in the
/// background on Android.
///
/// Android freezes a backgrounded app within seconds and may kill it soon
/// after, dropping every connection. While anything is open, a foreground
/// service (android/.../SessionService.kt) holds the process up and shows a
/// notification naming what is open, with Disconnect All. Other platforms
/// keep a backgrounded app running anyway, so this does nothing there.
class SessionKeepAlive {
  SessionKeepAlive({
    required this.sessions,
    required this.tunnels,
    required this.settings,
    @visibleForTesting MethodChannel? channel,
    @visibleForTesting bool? enabled,
  }) : _channel = channel ?? const MethodChannel('app.periscope/keepalive'),
       _enabled = enabled ?? (!kIsWeb && Platform.isAndroid);

  final SessionManager sessions;
  final TunnelManager tunnels;
  final SettingsStore settings;
  final MethodChannel _channel;
  final bool _enabled;

  /// What the notification last said, so an unrelated change does not
  /// repost it.
  String? _shown;

  void start() {
    if (!_enabled) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'disconnectAll') await disconnectAll();
    });
    sessions.addListener(_update);
    tunnels.addListener(_update);
    settings.addListener(_update);
    _update();
  }

  void dispose() {
    sessions.removeListener(_update);
    tunnels.removeListener(_update);
    settings.removeListener(_update);
  }

  /// Asks Android, once ever, to let the sessions notification show. Called
  /// when a session is up, so the question does not land on top of the
  /// connection's own (a certificate, a password).
  static Future<void> askForNotifications() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await const MethodChannel(
        'app.periscope/keepalive',
      ).invokeMethod<void>('askNotifications');
    } catch (_) {}
  }

  /// Ends every session and port forward: the notification's button.
  Future<void> disconnectAll() async {
    sessions.closeAll();
    await tunnels.stopEverything();
  }

  /// The names of what is open, each once, sessions first.
  @visibleForTesting
  List<String> openNames() => <String>{
    for (final s in sessions.sessions) s.host.label,
    ...tunnels.hostLabels,
  }.toList();

  void _update() {
    final names = settings.stayConnected ? openNames() : const <String>[];
    if (names.isEmpty) {
      if (_shown == null) return;
      _shown = null;
      _channel.invokeMethod<void>('hide').catchError((Object _) {});
      return;
    }
    final l = tr;
    final title = names.length == 1
        ? l.keepAliveOne(names.single)
        : l.keepAliveMany(names.length);
    final text = names.length == 1 ? l.keepAliveBody : names.join(', ');
    final key = '$title\n$text';
    if (key == _shown) return;
    _shown = key;
    _channel
        .invokeMethod<bool>('show', <String, String>{
          'title': title,
          'text': text,
          'action': l.keepAliveDisconnectAll,
          'channel': l.keepAliveChannel,
        })
        .catchError((Object _) => false);
  }
}
