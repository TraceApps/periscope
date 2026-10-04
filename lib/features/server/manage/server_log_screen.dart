import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/app_scope.dart';
import '../../../l10n/l10n.dart';
import 'log_screen.dart';

/// The latest lines the server wrote to its log (Server Settings,
/// Diagnostics; admins only): newest at the bottom, with a filter, Wake
/// Only (every wake's `wake:` lines), Copy, and Share or Save. The web
/// console's Settings, Diagnostics has the same.
class ServerLogScreen extends StatelessWidget {
  const ServerLogScreen({this.fetch, super.key});

  /// Reads the log, `?filter=wake` with [wakeOnly]; the server's, unless a
  /// test stands in.
  final Future<String> Function(bool wakeOnly)? fetch;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final server = AppScope.of(context).server;
    return LogScreen(
      title: l.adminServerLog,
      intro: l.serverLogIntro,
      wakeOnlyFilter: true,
      fetch: (wakeOnly) async {
        final read = fetch;
        if (read != null) return read(wakeOnly);
        final bytes = await server!.apiBytes(
          '/server-log${wakeOnly ? '?filter=wake' : ''}',
        );
        return utf8.decode(bytes, allowMalformed: true);
      },
      fileName: () =>
          'periscope-server-log-'
          '${DateFormat('yyyyMMdd-HHmmss').format(DateTime.now())}',
      empty: (wakeOnly) => wakeOnly ? l.serverLogNoWakes : l.serverLogNone,
    );
  }
}
