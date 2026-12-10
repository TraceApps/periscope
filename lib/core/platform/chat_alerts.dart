import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A session's chat while the app is in the background: the system's
/// notification, with a reply box (Android, ChatAlerts.kt). The desktop app
/// posts no notifications of its own, so there the chime is all.
class ChatAlerts {
  ChatAlerts._();

  @visibleForTesting
  static MethodChannel channel = const MethodChannel('app.periscope/chat');

  static final List<void Function(String key, String text)> _replies =
      <void Function(String key, String text)>[];

  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// [reply] gets a reply typed in a notification: the session's [key]
  /// (its saved computer's id) and the text.
  static void listen(void Function(String key, String text) reply) {
    if (!supported) return;
    _replies.add(reply);
    channel.setMethodCallHandler((call) async {
      if (call.method != 'reply' || call.arguments is! Map) return;
      final a = call.arguments as Map<Object?, Object?>;
      final key = a['key'];
      final text = a['text'];
      if (key is! String || text is! String) return;
      for (final r in List<void Function(String, String)>.of(_replies)) {
        r(key, text);
      }
    });
  }

  static void forget(void Function(String key, String text) reply) {
    _replies.remove(reply);
    if (_replies.isEmpty && supported) channel.setMethodCallHandler(null);
  }

  /// [title] (who wrote) said [text]; [summary] ("3 new messages") once
  /// there's more than one [unread]; [reply] the reply box's label.
  static Future<void> show({
    required String key,
    required String title,
    required String text,
    required int unread,
    required String channelName,
    required String reply,
    required String summary,
  }) async {
    if (!supported) return;
    try {
      await channel.invokeMethod<void>('show', <String, Object?>{
        'key': key,
        'title': title,
        'text': text,
        'unread': unread,
        'channel': channelName,
        'reply': reply,
        'summary': summary,
      });
    } on PlatformException {
      // Notifications not allowed: the chat waits in the app.
    }
  }

  static Future<void> clear() async {
    if (!supported) return;
    try {
      await channel.invokeMethod<void>('clear');
    } on PlatformException {
      // Nothing to clear.
    }
  }
}
