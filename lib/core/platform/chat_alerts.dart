import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../src/rust/api/chat_notice.dart' as rust;

/// A session's chat while the app isn't in front: the system's notification,
/// with who wrote and what, Open, and a reply box where the system has one.
/// Android through ChatAlerts.kt; Linux (the desktop's notification
/// service, its inline reply on KDE Plasma) and Windows (a toast with a text
/// box and Send) through the Rust side, api/chat_notice.rs. Silent: the
/// session plays its own chime, as Play Sound says.
class ChatAlerts {
  ChatAlerts._();

  @visibleForTesting
  static MethodChannel channel = const MethodChannel('app.periscope/chat');

  /// The Linux window's own channel: brought forward with the desktop's
  /// activation token (linux/runner/my_application.cc).
  static const MethodChannel _window = MethodChannel('app.periscope/window');

  static final List<void Function(String key, String text)> _replies =
      <void Function(String key, String text)>[];
  static final List<void Function(String key)> _opens =
      <void Function(String key)>[];
  static StreamSubscription<rust.ChatNoticeEvent>? _desktop;

  static bool get _android => !kIsWeb && Platform.isAndroid;

  /// The desktop's notifications come from the Rust side; tests stand in.
  @visibleForTesting
  static bool? desktopOverride;

  static bool get _desktopSupported =>
      desktopOverride ??
      (!kIsWeb && (Platform.isLinux || Platform.isWindows));

  static bool get supported => _android || _desktopSupported;

  /// [reply] gets a reply typed in a notification: the session's [key]
  /// (its saved computer's id) and the text; [open], Open (or the
  /// notification itself) for that session, once the window is in front.
  static void listen(
    void Function(String key, String text) reply, {
    void Function(String key)? open,
  }) {
    if (!supported) return;
    _replies.add(reply);
    if (open != null) _opens.add(open);
    if (_android) {
      channel.setMethodCallHandler((call) async {
        final a = call.arguments;
        if (call.method == 'open' && a is String) {
          _opened(a);
          return;
        }
        if (call.method != 'reply' || a is! Map) return;
        final key = a['key'];
        final text = a['text'];
        if (key is! String || text is! String) return;
        _replied(key, text);
      });
    } else {
      try {
        _desktop ??= rust.chatNoticeEvents().listen(heard);
      } catch (_) {
        // No Rust side (a test): nothing will come.
      }
    }
  }

  static void forget(
    void Function(String key, String text) reply, {
    void Function(String key)? open,
  }) {
    _replies.remove(reply);
    if (open != null) _opens.remove(open);
    if (_replies.isNotEmpty || !supported) return;
    if (_android) channel.setMethodCallHandler(null);
  }

  /// What was done with a desktop notification.
  @visibleForTesting
  static void heard(rust.ChatNoticeEvent event) {
    switch (event) {
      case rust.ChatNoticeEvent_Reply(:final key, :final text):
        _replied(key, text);
      case rust.ChatNoticeEvent_Open(:final key, :final token):
        unawaited(_front(token).whenComplete(() => _opened(key)));
    }
  }

  static void _replied(String key, String text) {
    for (final r in List<void Function(String, String)>.of(_replies)) {
      r(key, text);
    }
  }

  static void _opened(String key) {
    for (final o in List<void Function(String)>.of(_opens)) {
      o(key);
    }
  }

  /// The window to the front (with the activation token the notification
  /// gave, so a Wayland desktop lets it).
  static Future<void> _front(String? token) async {
    if (desktopOverride != null) return;
    try {
      await _window.invokeMethod<void>('present', token);
    } on MissingPluginException {
      // Windows: the session raises its window itself (window_manager).
    } on PlatformException {
      // Left where it is.
    }
  }

  /// [title] (who wrote) said [text]; [summary] ("3 new messages") once
  /// there's more than one [unread]; [reply] the reply box's label, [send]
  /// and [open] the buttons'.
  static Future<void> show({
    required String key,
    required String title,
    required String text,
    required int unread,
    required String channelName,
    required String reply,
    required String summary,
    required String send,
    required String open,
  }) async {
    if (!supported) return;
    if (!_android) {
      try {
        showDesktop(
          rust.ChatNotice(
            key: key,
            from: title,
            text: text,
            unread: unread,
            summary: summary,
            reply: reply,
            send: send,
            open: open,
          ),
        );
      } catch (_) {
        // No notifications here: the chime and the badge stand.
      }
      return;
    }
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

  /// Session [key]'s notification taken away, or every one's.
  static Future<void> clear({String? key}) async {
    if (!supported) return;
    if (!_android) {
      try {
        clearDesktop(key);
      } catch (_) {
        // Nothing to clear.
      }
      return;
    }
    try {
      await channel.invokeMethod<void>('clear', key);
    } on PlatformException {
      // Nothing to clear.
    }
  }

  @visibleForTesting
  static void Function(rust.ChatNotice notice) showDesktop = (notice) =>
      rust.chatNoticeShow(notice: notice);

  @visibleForTesting
  static void Function(String? key) clearDesktop = (key) =>
      rust.chatNoticeClear(key: key);
}
