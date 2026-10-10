import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../sessions/session_manager.dart';
import 'periscope_server.dart';

/// Helping someone who isn't on the server: a help link to send them
/// (shared from here, or copied), then their computer, once they've run
/// it, to connect to. Their computer asks them first.
Future<void> showHelpSomeone(BuildContext context, PeriscopeServer server) =>
    showDialog<void>(context: context, builder: (_) => _HelpSomeone(server));

class _HelpSomeone extends StatefulWidget {
  const _HelpSomeone(this.server);
  final PeriscopeServer server;

  @override
  State<_HelpSomeone> createState() => _HelpSomeoneState();
}

class _HelpSomeoneState extends State<_HelpSomeone> {
  HelpLink? _link;
  Host? _ready;
  String? _error;
  bool _busy = false;
  Timer? _watch;

  @override
  void dispose() {
    _watch?.cancel();
    super.dispose();
  }

  Future<void> _make() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final link = await widget.server.makeHelpLink();
      if (!mounted) return;
      setState(() {
        _link = link;
        _busy = false;
      });
      // Watched while this is open: every couple of seconds is plenty for
      // someone pasting a command.
      _watch = Timer.periodic(const Duration(seconds: 2), (_) => _check());
      unawaited(_share());
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _check() async {
    final link = _link;
    if (link == null || _ready != null) return;
    try {
      final host = await widget.server.helped(link);
      if (host != null && mounted) {
        _watch?.cancel();
        setState(() => _ready = host);
      }
    } on ServerException {
      // Tried again in a moment.
    }
  }

  Future<void> _share() async {
    final link = _link;
    if (link == null) return;
    await SharePlus.instance.share(
      ShareParams(
        text: tr.helpShareText(link.url),
        subject: tr.helpShareSubject,
      ),
    );
  }

  Future<void> _copy() async {
    final link = _link;
    if (link == null) return;
    await Clipboard.setData(ClipboardData(text: link.url));
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(context.l10n.helpCopied)));
    }
  }

  void _connect() {
    final host = _ready;
    if (host == null) return;
    final sessions = AppScope.of(context).sessions;
    Navigator.of(context).pop();
    sessions.open(host, SessionKind.desktop);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final ready = _ready;
    final link = _link;
    return AlertDialog(
      title: Text(ready != null ? l.helpReadyTitle(ready.label) : l.helpTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (ready != null)
              Text(l.helpReadyBody(ready.label))
            else if (link != null) ...<Widget>[
              Text(l.helpSendBody),
              const SizedBox(height: Tk.s3),
              SelectableText(link.url, style: t.bodySmall),
              const SizedBox(height: Tk.s4),
              Row(
                children: <Widget>[
                  const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: Tk.s3),
                  Expanded(child: Text(l.helpWaiting)),
                ],
              ),
            ] else ...<Widget>[
              Text(l.helpIntro),
              if (_error != null) ...<Widget>[
                const SizedBox(height: Tk.s3),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ],
        ),
      ),
      actions: <Widget>[
        if (ready != null) ...<Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.helpLater),
          ),
          FilledButton(onPressed: _connect, child: Text(l.commonConnect)),
        ] else if (link != null) ...<Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.helpClose),
          ),
          TextButton(onPressed: _copy, child: Text(l.helpCopy)),
          FilledButton.icon(
            onPressed: _share,
            icon: const Icon(PsIcons.export, size: 18),
            label: Text(l.helpShare),
          ),
        ] else ...<Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.commonCancel),
          ),
          FilledButton(
            onPressed: _busy ? null : _make,
            child: Text(l.helpMakeLink),
          ),
        ],
      ],
    );
  }
}
