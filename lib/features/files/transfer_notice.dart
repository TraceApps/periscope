import 'package:flutter/material.dart';

import '../session/widgets/session_overlay.dart';
import 'transfer_cancel.dart';

/// How far a transfer has come, with Cancel, in a session's notices (the
/// pill below the toolbar): it can't be lost while the transfer runs.
/// Another word may show over it for a moment (it comes back after), and it
/// never times out; only [end] takes it down. A second transfer's notice
/// comes in front, and the first comes back when it's done, as the browser
/// viewer's notice comes back with each step.
class TransferNotice {
  TransferNotice(
    this._notices, {
    required String text,
    required this.cancel,
    required this.cancelLabel,
  }) : _text = ValueNotifier<String>(text) {
    _bar = SnackBar(
      content: ValueListenableBuilder<String>(
        valueListenable: _text,
        builder: (context, text, _) => Text(text),
      ),
      action: SnackBarAction(label: cancelLabel, onPressed: cancel.cancel),
    );
    // In front at once, over whatever was said before.
    _notices
      ..hideCurrentSnackBar()
      ..hold(_bar);
  }

  final SessionNotices _notices;
  final TransferCancel cancel;
  final String cancelLabel;
  final ValueNotifier<String> _text;
  late final SnackBar _bar;
  bool _ended = false;

  /// Whether it's done (see [end]).
  bool get ended => _ended;

  /// What it says now: how far along.
  String get text => _text.value;
  set text(String value) {
    if (_ended) return;
    _text.value = value;
  }

  /// Done, however it went: taken down, so what became of it can be said.
  void end() {
    if (_ended) return;
    _ended = true;
    _notices.release(_bar);
  }
}
