import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/dialog_motion.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/spinner.dart';
import '../../l10n/l10n.dart';
import '../sessions/session_manager.dart';
import 'helper_invite_link.dart';
import 'periscope_server.dart';

/// Opens an Invite a Helper link, as the web console's HelperInvite dialog:
/// pasted in (from Help Someone's "I Have a Helper Invite"), or [link]
/// already read (one opened while signed out, after signing in). The
/// invite is checked without being used, then the session opens and the
/// offer uses it; the person being helped is asked to allow them first.
Future<void> showHelperInvite(
  BuildContext context,
  PeriscopeServer server, {
  HelperInviteLink? link,
}) => showPsDialog<void>(
  context: context,
  builder: (_) => HelperInviteDialog(server, link: link),
);

/// What the dialog shows.
enum _Step { asking, checking, gone, other, error }

@visibleForTesting
class HelperInviteDialog extends StatefulWidget {
  const HelperInviteDialog(this.server, {this.link, super.key});
  final PeriscopeServer server;
  final HelperInviteLink? link;

  @override
  State<HelperInviteDialog> createState() => _HelperInviteDialogState();
}

class _HelperInviteDialogState extends State<HelperInviteDialog> {
  final TextEditingController _text = TextEditingController();
  _Step _step = _Step.asking;
  HelperInviteLink? _link;

  /// Under the field (a link that isn't one), or the error step's words.
  String? _error;

  /// The field's text as last seen, so a move of the cursor isn't typing.
  String _typed = '';

  @override
  void initState() {
    super.initState();
    _text.addListener(() {
      // Typing puts away the last complaint, as on the web.
      final now = _text.text;
      setState(() {
        if (now != _typed) _error = null;
        _typed = now;
      });
    });
    if (widget.link case final link?) {
      _link = link;
      _step = _Step.checking;
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_check()));
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _open() {
    final link = HelperInviteLink.parse(_text.text);
    if (link == null) {
      setState(() => _error = context.l10n.helperInviteLinkBad);
      return;
    }
    _link = link;
    unawaited(_check());
  }

  Future<void> _check() async {
    final link = _link;
    if (link == null) return;
    final server = widget.server;
    // Another server's: this account can't use it.
    if (!link.isFor(server.addresses)) {
      setState(() => _step = _Step.other);
      return;
    }
    setState(() {
      _step = _Step.checking;
      _error = null;
    });
    try {
      final host = await server.openInvite(link);
      if (!mounted) return;
      final sessions = AppScope.of(context).sessions;
      Navigator.of(context).pop();
      sessions.open(host, SessionKind.desktop);
    } on ServerException catch (e) {
      if (!mounted) return;
      setState(() {
        final outcome = InviteOutcome.of(
          status: e.status,
          missing: e.missing,
        );
        _step = outcome == InviteOutcome.gone ? _Step.gone : _Step.error;
        _error = e.message;
      });
    }
  }

  static String _shown(String address) =>
      address.replaceFirst(RegExp(r'^https?://'), '');

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final close = Navigator.of(context).pop;
    return AlertDialog(
      title: DialogTitle(
        _step == _Step.gone ? l.helperInviteBadTitle : l.helperInviteTitle,
      ),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              switch (_step) {
                _Step.asking => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(l.helperInviteBody),
                    const SizedBox(height: Tk.s3),
                    LabeledField(
                      label: l.serverLinkField,
                      child: TextField(
                        key: const ValueKey<String>('helper-invite-link'),
                        controller: _text,
                        autofocus: true,
                        autocorrect: false,
                        keyboardType: TextInputType.url,
                        decoration: InputDecoration(
                          hintText: 'https://remote.example.com/connect/…',
                          errorText: _error,
                          errorMaxLines: 3,
                        ),
                        onSubmitted: (v) {
                          if (v.trim().isNotEmpty) _open();
                        },
                      ),
                    ),
                  ],
                ),
                _Step.checking => Container(
                  padding: const EdgeInsets.all(Tk.s3),
                  decoration: BoxDecoration(
                    color: c.canvas,
                    borderRadius: BorderRadius.circular(Tk.radius),
                  ),
                  child: Row(
                    children: <Widget>[
                      const SizedBox.square(
                        dimension: 16,
                        child: PsSpinner(strokeWidth: 2),
                      ),
                      const SizedBox(width: Tk.s3),
                      Expanded(
                        child: Text(
                          l.helperInviteChecking,
                          style: t.bodyMedium?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _Step.gone => Text(l.helperInviteGone),
                _Step.other => Text(
                  l.helperInviteOtherServer(
                    _shown(_link!.base),
                    _shown(widget.server.url ?? ''),
                  ),
                ),
                _Step.error => Text(
                  _error ?? '',
                  style: TextStyle(color: c.danger),
                ),
              },
            ],
          ),
        ),
      ),
      actions: <Widget>[
        switch (_step) {
          _Step.asking || _Step.checking || _Step.error => TextButton(
            onPressed: close,
            child: Text(l.commonCancel),
          ),
          _Step.gone || _Step.other => FilledButton(
            onPressed: close,
            child: Text(l.helpClose),
          ),
        },
        if (_step == _Step.asking)
          FilledButton(
            onPressed: _text.text.trim().isEmpty ? null : _open,
            child: Text(l.helperInviteOpen),
          ),
        if (_step == _Step.error)
          FilledButton(
            onPressed: () => unawaited(_check()),
            child: Text(l.commonTryAgain),
          ),
      ],
    );
  }
}
