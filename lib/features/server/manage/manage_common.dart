import 'dart:async';

import 'package:periscope/core/theme/ps_icons.g.dart';

import 'package:periscope/core/widgets/adaptive.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/format.dart';
import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/password_field.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import '../../../core/widgets/toast.dart';
import '../server_settings.dart' show showServerSignIn;
import '../../hosts/model/host_os.dart';
import '../../hosts/ui/os_badge.dart';
import '../../../core/widgets/dialog_motion.dart';

/// Runs [action] and says what happened: [done] as a note when it worked, the
/// server's own sentence when it didn't. True when it worked.
Future<bool> attempt(
  BuildContext context,
  Future<void> Function() action, {
  String? done,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await action();
    if (done != null) {
      messenger?.toast(done);
    }
    return true;
  } on ServerException catch (e) {
    messenger?.toast(e.message, error: true);
    return false;
  }
}

/// A short question with one text field; the answer, or null if canceled.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  String? body,
  String? confirm,
  int? maxLength,
  int maxLines = 1,
  bool allowEmpty = false,
  TextInputType? keyboard,
  Future<String?> Function(String value)? save,
  String? hint,
  String? helper,
  List<String> suggestions = const <String>[],
  List<String> names = const <String>[],
}) => showPsDialog<String>(
  context: context,
  builder: (_) => _AskText(
    title: title,
    label: label,
    initial: initial,
    body: body,
    confirm: confirm,
    maxLength: maxLength,
    maxLines: maxLines,
    allowEmpty: allowEmpty,
    keyboard: keyboard,
    save: save,
    hint: hint,
    helper: helper,
    suggestions: suggestions,
    names: names,
  ),
);

class _AskText extends StatefulWidget {
  const _AskText({
    required this.title,
    required this.label,
    required this.initial,
    required this.body,
    required this.confirm,
    required this.maxLength,
    required this.maxLines,
    required this.allowEmpty,
    required this.keyboard,
    this.save,
    this.hint,
    this.helper,
    this.suggestions = const <String>[],
    this.names = const <String>[],
  });

  /// In the empty field, and under it.
  final String? hint;
  final String? helper;

  /// Answers to tap, those that fit what's typed (the web's datalist).
  final List<String> suggestions;

  /// What the answer is for, listed under it (see [PickedNames]).
  final List<String> names;

  /// Saves the answer before the dialog closes: why it couldn't, or null
  /// once saved. What was typed stays, with why, until it's saved or
  /// canceled.
  final Future<String?> Function(String value)? save;
  final String title;
  final String label;
  final String initial;
  final String? body;
  final String? confirm;
  final int? maxLength;
  final int maxLines;
  final bool allowEmpty;
  final TextInputType? keyboard;

  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// The suggestions that fit what's typed, a dozen at most.
  List<String> get _offered {
    final typed = _text.text.trim().toLowerCase();
    return widget.suggestions
        .where((s) => s != typed && s.toLowerCase().contains(typed))
        .take(12)
        .toList();
  }

  bool get _ok =>
      !_saving && (widget.allowEmpty || _text.text.trim().isNotEmpty);
  bool _saving = false;
  String? _error;

  Future<void> _submit() async {
    if (!_ok) return;
    final value = _text.text.trim();
    final save = widget.save;
    if (save != null) {
      setState(() {
        _saving = true;
        _error = null;
      });
      final why = await save(value);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = why;
      });
      if (why != null) return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: DialogTitle(widget.title),
      scrollable: true,
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.body != null) ...<Widget>[
              Text(widget.body!),
              const SizedBox(height: Tk.s4),
            ],
            LabeledField(label: widget.label, child: TextField(
              controller: _text,
              autofocus: true,
              autocorrect: false,
              maxLength: widget.maxLength,
              maxLines: widget.maxLines,
              keyboardType: widget.keyboard,
              decoration: InputDecoration(
                hintText: widget.hint,
                helperText: widget.helper,
                helperMaxLines: 3,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: widget.maxLines == 1
                  ? (_) => unawaited(_submit())
                  : null,
            )),
            if (_offered.isNotEmpty) ...<Widget>[
              const SizedBox(height: Tk.s2),
              Wrap(
                spacing: Tk.s2,
                runSpacing: Tk.s2,
                children: <Widget>[
                  for (final s in _offered)
                    ActionChip(
                      avatar: const Icon(PsIcons.tag, size: 16),
                      label: Text(s),
                      onPressed: () => setState(
                        () => _text.value = TextEditingValue(
                          text: s,
                          selection: TextSelection.collapsed(offset: s.length),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (widget.names.isNotEmpty) ...<Widget>[
              const SizedBox(height: Tk.s4),
              PickedNames(widget.names),
            ],
            if (_error case final why?) ...<Widget>[
              const SizedBox(height: Tk.s2),
              Semantics(
                liveRegion: true,
                child: Text(
                  why,
                  style: TextStyle(color: PsColors.of(context).danger),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: _ok ? () => unawaited(_submit()) : null,
          child: Text(widget.confirm ?? l.manageSave),
        ),
      ],
    );
  }
}

/// A password asked for before something sensitive; null if canceled.
Future<String?> askPassword(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
  bool danger = false,
}) => showPsDialog<String>(
  context: context,
  builder: (_) =>
      _AskPassword(title: title, body: body, confirm: confirm, danger: danger),
);

class _AskPassword extends StatefulWidget {
  const _AskPassword({
    required this.title,
    required this.body,
    required this.confirm,
    this.danger = false,
  });
  final String title;
  final String body;
  final String confirm;
  final bool danger;

  @override
  State<_AskPassword> createState() => _AskPasswordState();
}

class _AskPasswordState extends State<_AskPassword> {
  final TextEditingController _password = TextEditingController();

  @override
  void initState() {
    super.initState();
    _password.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: DialogTitle(widget.title),
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(widget.body),
            const SizedBox(height: Tk.s4),
            PasswordField(
              controller: _password,
              autofocus: true,
              onSubmitted: (v) {
                if (v.isNotEmpty) Navigator.of(context).pop(v);
              },
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(
          style: widget.danger ? dangerButtonStyle(context) : null,
          onPressed: _password.text.isEmpty
              ? null
              : () => Navigator.of(context).pop(_password.text),
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}

/// Asks before doing something that can't be undone; true to go ahead.
/// [quote]: what it's about, quoted under the body (a note to delete), as
/// the web console's blockquote.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  bool danger = true,
  bool focusAction = false,
  String? quote,
}) async {
  final go = await showPsDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: DialogTitle(title),
      content: quote == null
          ? Text(body)
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(body),
                const SizedBox(height: Tk.s4),
                ConfirmQuote(quote),
              ],
            ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(ctx.l10n.commonCancel),
        ),
        FilledButton(
          // Focused at once where going ahead is the expected answer and
          // undoes nothing ([focusAction], never with [danger]).
          autofocus: focusAction && !danger,
          style: danger ? dangerButtonStyle(ctx) : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return go ?? false;
}

/// Asks before [run], and does it from the dialog, which stays open with why
/// if it fails (as the web console's RemoveDialog). True once it's done, also
/// when the dialog was closed while it was going.
Future<bool> confirmAndRun(
  BuildContext context, {
  required String title,
  required Widget content,
  required String action,
  required Future<Object?> Function() run,
}) async {
  Future<bool>? going;
  await showPsDialog<void>(
    context: context,
    builder: (_) => _ConfirmAndRun(
      title: title,
      content: content,
      action: action,
      run: run,
      onRun: (done) => going = done,
    ),
  );
  return await going ?? false;
}

class _ConfirmAndRun extends StatefulWidget {
  const _ConfirmAndRun({
    required this.title,
    required this.content,
    required this.action,
    required this.run,
    required this.onRun,
  });
  final String title;
  final Widget content;
  final String action;
  final Future<Object?> Function() run;

  /// Told each try, for whoever asked: whether it worked.
  final ValueChanged<Future<bool>> onRun;

  @override
  State<_ConfirmAndRun> createState() => _ConfirmAndRunState();
}

class _ConfirmAndRunState extends State<_ConfirmAndRun> {
  bool _busy = false;
  String? _error;

  Future<bool> _go() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    // Not closed, nor on its way out (popping then would close the page).
    bool open() => mounted && (route?.isActive ?? false);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.run();
      if (open()) navigator.pop();
      return true;
    } on ServerException catch (e) {
      if (open()) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      } else {
        // Closed meanwhile: said on the page instead.
        messenger?.toast(e.message, error: true);
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: DialogTitle(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          widget.content,
          if (_error case final error?) ...<Widget>[
            const SizedBox(height: Tk.s3),
            DialogError(error),
          ],
        ],
      ),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.commonCancel),
      ),
      FilledButton(
        style: dangerButtonStyle(context),
        onPressed: _busy ? null : () => widget.onRun(_go()),
        child: Text(widget.action),
      ),
    ],
  );
}

/// Why what a dialog tried didn't work, in the dialog, said aloud too.
class DialogError extends StatelessWidget {
  const DialogError(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(text, style: TextStyle(color: PsColors.of(context).danger)),
  );
}

/// What a bulk action goes for: up to six names, then "and 3 more", as the
/// web console's BulkDialog lists them.
class PickedNames extends StatelessWidget {
  const PickedNames(this.names, {super.key});

  final List<String> names;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: <Widget>[
      for (final name in names.take(6)) Chip(label: Text(name)),
      if (names.length > 6)
        Chip(label: Text(context.l10n.bulkAndMore(names.length - 6))),
    ],
  );
}

/// [text] quoted in a confirm: a rule down its side, scrolling past a
/// third of the screen's height (the web console's blockquote).
class ConfirmQuote extends StatelessWidget {
  const ConfirmQuote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.3,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: c.borderStrong, width: 3)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: Tk.s3,
            vertical: Tk.s2,
          ),
          child: Text(text, style: TypeRoles.body.style(c.textSecondary)),
        ),
      ),
    );
  }
}

/// Puts [text] on the clipboard and says so.
Future<void> copyText(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .toast(context.l10n.manageCopied);
  }
}

/// A moment the server reported (Unix seconds), for a person.
String whenText(BuildContext context, int? unix) {
  if (unix == null || unix == 0) return context.l10n.manageNever;
  final at = DateTime.fromMillisecondsSinceEpoch(unix * 1000);
  final locale = Localizations.localeOf(context).toString();
  return '${DateFormat.yMMMd(locale).format(at)} ${DateFormat.jm(locale).format(at)}';
}

/// How long ago a moment the server reported was (Unix seconds): "Just
/// now", "51 min ago", "Yesterday", as the web console's ago().
String agoText(BuildContext context, int? unix) {
  if (unix == null || unix == 0) return context.l10n.manageNever;
  return timeAgo(
    DateTime.fromMillisecondsSinceEpoch(unix * 1000),
    context.l10n,
  );
}

/// Until when something works: "until 7:44 PM", "until tomorrow at 7:44 PM",
/// "until Friday at 7:44 PM", as the web console's until().
String untilText(BuildContext context, int unix) {
  final l = context.l10n;
  final locale = Localizations.localeOf(context).toString();
  final at = DateTime.fromMillisecondsSinceEpoch(unix * 1000);
  final now = DateTime.now();
  final time = DateFormat.jm(locale).format(at);
  final days = calendarDays(now, at);
  if (days <= 0) return l.timeUntil(time);
  if (days == 1) return l.timeUntilTomorrow(time);
  return l.timeUntilDay(
    days < 7
        ? DateFormat.EEEE(locale).format(at)
        : DateFormat.MMMd(locale).format(at),
    time,
  );
}

/// The time of day of a moment the server reported, "8:22 PM".
String clockText(BuildContext context, int unix) =>
    DateFormat.jm(Localizations.localeOf(context).toString())
        .format(DateTime.fromMillisecondsSinceEpoch(unix * 1000));

/// A list's state while it loads: "Loading…" with a spinner, or a banner
/// with why it didn't and Try Again, where the content goes: at the top,
/// under the page's header and filters, which stay (as the web console's),
/// so nothing jumps when it arrives. [padded]: on a page of its own, with a
/// page's margins; false inside a page that has them.
class LoadState extends StatelessWidget {
  const LoadState({
    required this.error,
    required this.onRetry,
    this.padded = true,
    super.key,
  });
  final String? error;
  final VoidCallback onRetry;
  final bool padded;

  @override
  Widget build(BuildContext context) {
    final state = error == null
        ? const PageLoading()
        : LoadErrorBanner(error: error!, onRetry: onRetry);
    if (!padded) return state;
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s5, 0),
        child: state,
      ),
    );
  }
}

/// A reload that failed over a page still showing what it last had: why,
/// and Try Again (or Sign In Again when the session is over), as the web
/// console's LoadError above its page.
class LoadErrorBanner extends StatelessWidget {
  const LoadErrorBanner({
    required this.error,
    required this.onRetry,
    super.key,
  });
  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final server = AppScope.of(context).server;
    final again = server != null && server.needsSignIn ? server : null;
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: Tk.s4),
        padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s3, Tk.s3),
        decoration: BoxDecoration(
          color: c.dangerMuted,
          border: Border.all(
            color: Color.lerp(c.danger, c.border, 0.55) ?? c.danger,
          ),
          borderRadius: BorderRadius.circular(Tk.radius),
        ),
        child: Row(
          children: <Widget>[
            Icon(PsIcons.warningCircle, size: 20, color: c.danger),
            const SizedBox(width: Tk.s3),
            Expanded(
              child: Text(
                l.manageLoadFailed(error),
                style: TypeRoles.body.style(c.danger),
              ),
            ),
            const SizedBox(width: Tk.s3),
            if (again != null)
              FilledButton(
                onPressed: () async {
                  if (await showServerSignIn(context, again)) onRetry();
                },
                child: Text(l.serverSignInAgain),
              )
            else
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(PsIcons.arrowCounterClockwise, size: 18),
                label: Text(l.manageTryAgain),
              ),
          ],
        ),
      ),
    );
  }
}

/// Loads something from the server for a screen and keeps it, with the
/// reason it failed; [reload] asks again.
mixin ServerLoader<T extends StatefulWidget, V> on State<T> {
  V? data;
  String? loadError;

  Future<V> fetch();

  Future<void> reload() async {
    try {
      final got = await fetch();
      if (mounted) {
        setState(() {
          data = got;
          loadError = null;
        });
      }
    } on ServerException catch (e) {
      if (!mounted) return;
      // A page this server doesn't have yet (an older server): said so,
      // with what to do, rather than "Not found".
      final older = e.missing
          ? context.l10n.manageNeedsNewerServer(
              AppScope.of(context).server?.title ?? '',
            )
          : null;
      setState(() => loadError = older ?? e.message);
    }
  }

  bool _started = false;

  // The first load needs the app's scope, which isn't readable in initState.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(reload());
  }
}

/// A small pill beside a name (You, Two-step on, This Device, a provider
/// that's Off), as the web console's tag pills and chips.
class Pill extends StatelessWidget {
  const Pill(this.label, {this.accent = false, this.icon, this.tooltip, super.key});
  final String label;
  final bool accent;
  final IconData? icon;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final color = accent ? c.accent : c.textSecondary;
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: Tk.s2, vertical: 2),
      decoration: BoxDecoration(
        color: accent ? c.accentMuted : c.surfaceHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    return tooltip == null ? pill : Tooltip(message: tooltip!, child: pill);
  }
}

/// The OS badge for a computer the server lists by its os-release id
/// ("arch", "windows"), as the web console's OsBadge: the same badge as
/// everywhere else.
Widget serverOsBadge(String? id, {String? name, double size = 36}) => OsBadge(
  os: HostOs(
    id: id ?? 'linux',
    name: name ?? '',
    source: OsSource.agent,
    checked: DateTime.fromMillisecondsSinceEpoch(0),
  ),
  size: size,
);
