import 'dart:async';

import 'package:flutter/material.dart';

import 'transfer_cancel.dart';

/// How far a transfer has come, with Cancel, at the foot of a session: a
/// SnackBar that can't be lost while the transfer runs. Another notice may
/// take its place for a moment (it waits behind it, then comes back), a
/// swipe doesn't take it away, and it never times out; only [end] does.
/// A second transfer's notice comes in front, and the first comes back when
/// it's done,
/// as the browser viewer's notice comes back with each step.
class TransferNotice {
  TransferNotice(
    this._messenger, {
    required String text,
    required this.cancel,
    required this.cancelLabel,
  }) : _text = ValueNotifier<String>(text) {
    // In front at once, as any new notice is: one already showing (another
    // transfer's, say) waits behind it and comes back when it's done.
    _show(pushAside: true);
  }

  final ScaffoldMessengerState _messenger;
  final TransferCancel cancel;
  final String cancelLabel;
  final ValueNotifier<String> _text;

  /// Shown or waiting its turn now.
  bool _queued = false;

  /// On screen now (its words drawn).
  bool _onScreen = false;
  bool _ended = false;

  /// Whether it's done (see [end]).
  bool get ended => _ended;

  /// What it says now: how far along.
  String get text => _text.value;
  set text(String value) {
    if (_ended) return;
    _text.value = value;
    if (!_queued) _show();
  }

  void _show({bool pushAside = false}) {
    if (_ended || !_messenger.mounted) return;
    _queued = true;
    if (pushAside) _messenger.hideCurrentSnackBar();
    final shown = _messenger.showSnackBar(
      SnackBar(
        content: ValueListenableBuilder<String>(
          valueListenable: _text,
          builder: (context, text, _) {
            if (_ended) {
              // Its turn came after it ended (it waited behind another
              // notice): gone at once.
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (_messenger.mounted && _onScreen) {
                  _messenger.removeCurrentSnackBar();
                }
              });
            }
            _onScreen = true;
            return Text(text);
          },
        ),
        // Only [end] takes it down.
        duration: const Duration(days: 1),
        dismissDirection: DismissDirection.none,
        action: SnackBarAction(label: cancelLabel, onPressed: cancel.cancel),
      ),
    );
    unawaited(
      shown.closed.then((reason) {
        _queued = false;
        _onScreen = false;
        // Pushed aside by another notice: back once that one's had its
        // turn. Cancel is ending it, so not after that.
        if (!_ended && reason != SnackBarClosedReason.action) _show();
      }),
    );
  }

  /// Done, however it went: taken down, so [then] (what became of it) can
  /// be said.
  void end() {
    if (_ended) return;
    _ended = true;
    if (_onScreen && _messenger.mounted) _messenger.hideCurrentSnackBar();
  }
}
