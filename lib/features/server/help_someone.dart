import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/widgets/adaptive.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../sessions/session_manager.dart';
import 'manage/manage_common.dart' show untilText;
import 'helper_invite_dialog.dart';
import 'manage/help_reports_screen.dart';
import 'periscope_server.dart';
import '../../core/widgets/toast.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/spinner.dart';
import '../../core/widgets/dialog_motion.dart';

/// Helping someone who isn't on the server, as the web console does it: a
/// code to read out (they type it at the server's help page), or a link to
/// send them; how far they've got, live; then their computer, once they've
/// run it, to connect to. Their computer asks them first.
Future<void> showHelpSomeone(BuildContext context, PeriscopeServer server) =>
    showPsDialog<void>(context: context, builder: (_) => _HelpSomeone(server));

class _HelpSomeone extends StatefulWidget {
  const _HelpSomeone(this.server);
  final PeriscopeServer server;

  @override
  State<_HelpSomeone> createState() => _HelpSomeoneState();
}

class _HelpSomeoneState extends State<_HelpSomeone> {
  HelpLink? _link;
  Host? _ready;
  bool _opened = false;

  /// Its hour up (or taken back) before anyone used it.
  bool _ranOut = false;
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
        _opened = false;
        _ranOut = false;
      });
      // Watched while this is open: every couple of seconds is plenty for
      // someone typing a code.
      _watch?.cancel();
      _watch = Timer.periodic(const Duration(seconds: 2), (_) => _check());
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
      final p = await widget.server.helpProgress(link);
      if (!mounted) return;
      setState(() {
        _opened = p.opened;
        if (p.host != null) {
          _ready = p.host;
          _watch?.cancel();
        } else if (p.ranOut) {
          _ranOut = true;
          _watch?.cancel();
        }
      });
    } on ServerException {
      // Tried again in a moment.
    }
  }

  /// Cancel Code: taken back, so it can't be used, and the dialog closes.
  Future<void> _cancelCode() async {
    final link = _link;
    if (link == null) return;
    setState(() => _busy = true);
    try {
      await widget.server.cancelHelpLink(link);
      if (mounted) Navigator.of(context).pop();
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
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

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.toast(context.l10n.helpCopied);
    }
  }

  /// I Have a Helper Invite: this closes, and the invite's dialog opens.
  void _haveInvite() {
    final navigator = Navigator.of(context);
    navigator.pop();
    unawaited(showHelperInvite(navigator.context, widget.server));
  }

  void _reports() {
    final navigator = Navigator.of(context);
    final back = context.l10n.navHosts;
    navigator.pop();
    unawaited(openHelpReports(navigator.context, backLabel: back, server: widget.server));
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
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final ready = _ready;
    final link = _link;
    final code = link?.code;
    // The page as it's read out: no https://.
    final page = (link?.codePage ?? '').replaceFirst(RegExp(r'^https?://'), '');

    Widget copyRow(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: Tk.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(label, style: t.labelMedium?.copyWith(color: c.textSecondary)),
          const SizedBox(height: 4),
          Row(
            children: <Widget>[
              Expanded(
                child: SelectableText(
                  value,
                  style: monoStyle(context, size: 12),
                ),
              ),
              IconButton(
                tooltip: l.helpCopy,
                icon: const Icon(PsIcons.copy, size: 18),
                onPressed: () => unawaited(_copy(value)),
              ),
            ],
          ),
        ],
      ),
    );

    return AlertDialog(
      // A phone's margins as the web console's (16, not Material's 40): more
      // room for the code.
      insetPadding: MediaQuery.sizeOf(context).width < pageHeaderCompactWidth
          ? const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s6)
          : null,
      title: DialogTitle(
        ready != null ? l.helpReadyTitle(ready.label) : l.helpTitle,
      ),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (ready != null) ...<Widget>[
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(Tk.s3),
                    decoration: BoxDecoration(
                      color: c.accentMuted,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(PsIcons.checkCircle, size: 28, color: c.accent),
                  ),
                ),
                const SizedBox(height: Tk.s3),
                Text(l.helpReadyBody(ready.label), textAlign: TextAlign.center),
              ] else if (link != null && _ranOut) ...<Widget>[
                Text(l.helpCodeRanOut),
                // Get a New Code that didn't work says why, as the web's.
                if (_error != null) ...<Widget>[
                  const SizedBox(height: Tk.s3),
                  Text(_error!, style: TextStyle(color: c.danger)),
                ],
              ] else if (link != null) ...<Widget>[
                if (code != null) ...<Widget>[
                  Text.rich(_withPage(l.helpCodeAsk(page), page, t)),
                  const SizedBox(height: Tk.s3),
                  // In threes, as it's read out.
                  Semantics(
                    label: code,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: Tk.s4,
                        horizontal: Tk.s4,
                      ),
                      decoration: BoxDecoration(
                        color: c.canvas,
                        borderRadius: BorderRadius.circular(Tk.radius),
                        border: Border.all(color: c.border),
                      ),
                      alignment: Alignment.center,
                      child: ExcludeSemantics(
                        // One line, always: smaller on a narrow phone
                        // rather than a group on a line of its own.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            <String>[
                              for (var i = 0; i < code.length; i += 3)
                                code.substring(
                                  i,
                                  (i + 3).clamp(0, code.length),
                                ),
                            ].join(' '),
                            maxLines: 1,
                            softWrap: false,
                            style: monoStyle(context, size: 34, color: c.accent)
                                .copyWith(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 4,
                                ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: Tk.s2),
                  Text(
                    link.expires == null
                        ? l.helpCodeHint
                        : '${l.helpCodeHint} ${l.helpWorksUntil(untilText(context, link.expires!))}',
                    style: t.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: Tk.s2),
                ],
                // A phone's camera opens the link: nothing typed there.
                if (link.qr case final qr?) ...<Widget>[
                  const SizedBox(height: Tk.s2),
                  Row(
                    children: <Widget>[
                      Container(
                        color: Colors.white,
                        padding: const EdgeInsets.all(Tk.s1),
                        child: SvgPicture.string(qr, width: 112, height: 112),
                      ),
                      const SizedBox(width: Tk.s3),
                      Expanded(
                        child: Text(
                          l.helpQrHint,
                          style: t.bodySmall?.copyWith(color: c.textSecondary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Tk.s2),
                ],
                Theme(
                  data: Theme.of(context)
                      .copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    // Opening and closing over the quick token on its ease, as the web
                    // console's <details>.
                    expansionAnimationStyle: AnimationStyle(
                      duration: Tk.quick,
                      curve: Tk.ease,
                      reverseCurve: Tk.exitReverse,
                    ),
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: EdgeInsets.zero,
                    // With no code (an older server), the link is the way.
                    initiallyExpanded: code == null,
                    title: Text(
                      l.helpOrLink,
                      style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    children: <Widget>[
                      copyRow(l.helpLinkLabel, link.url),
                      if (link.command case final command?)
                        copyRow(l.helpCommandLabel, command),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: () => unawaited(_share()),
                          icon: const Icon(PsIcons.export, size: 18),
                          label: Text(l.helpShare),
                        ),
                      ),
                      const SizedBox(height: Tk.s3),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Tk.s3,
                    vertical: Tk.s3,
                  ),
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
                          _opened ? l.helpWaitingRun : l.helpWaitingOpen,
                          style: t.bodyMedium?.copyWith(color: c.textSecondary),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: Tk.s3),
                  Text(_error!, style: TextStyle(color: c.danger)),
                ],
              ] else ...<Widget>[
                Text(l.helpIntro),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: Tk.s3),
                  Text(_error!, style: TextStyle(color: c.danger)),
                ],
                // The other way round: a helper in someone's help session
                // sent this person a link to join it.
                const SizedBox(height: Tk.s3),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      l.helperInviteHaveBody,
                      style: t.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _haveInvite,
                      child: Text(l.helperInviteHave),
                    ),
                  ],
                ),
                // What happened in earlier ones: their Session Reports.
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      l.reportsHelpBody,
                      style: t.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                    TextButton(
                      onPressed: _reports,
                      child: Text(l.reportsTitle),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        if (ready != null) ...<Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.helpLater),
          ),
          FilledButton(onPressed: _connect, child: Text(l.commonConnect)),
        ] else if (link != null && _ranOut) ...<Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.helpClose),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _make,
            icon: const Icon(PsIcons.headset, size: 18),
            label: Text(l.helpNewCode),
          ),
        ] else if (link != null) ...<Widget>[
          TextButton(
            onPressed: _busy ? null : () => unawaited(_cancelCode()),
            child: Text(l.helpCancelCode),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.helpClose),
          ),
        ] else ...<Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.commonCancel),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _make,
            icon: const Icon(PsIcons.headset, size: 18),
            label: Text(l.helpGetCode),
          ),
        ],
      ],
    );
  }

  /// [text] with [page] in it set in bold, as the web console shows it.
  static TextSpan _withPage(String text, String page, TextTheme t) {
    final at = page.isEmpty ? -1 : text.indexOf(page);
    if (at < 0) return TextSpan(text: text);
    return TextSpan(
      children: <TextSpan>[
        TextSpan(text: text.substring(0, at)),
        TextSpan(
          text: page,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        TextSpan(text: text.substring(at + page.length)),
      ],
    );
  }
}
