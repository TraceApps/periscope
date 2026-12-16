import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';

import '../../app/app_scope.dart';
import '../../core/platform/help_device.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/periscope_mark.dart';
import '../files/downloads.dart' show formatBytes;
import '../../l10n/l10n.dart';
import '../chat/chat_view.dart';
import 'help_session.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/spinner.dart';
import '../../core/widgets/loading_bar.dart';
import '../../core/widgets/dialog_motion.dart';

/// Opens Get Help: this phone shared with someone helping. [link]: from a
/// server's /help page (periscope://help?link=...), straight to who it's from.
/// Already open, it's the one used: a link it takes if nothing's started
/// (two sessions at once would stop each other).
Future<void> showGetHelp(BuildContext context, {String? link}) async {
  final open = _GetHelpScreenState._open;
  if (open != null) {
    if (link != null) open._useLink(link);
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => GetHelpScreen(link: link)));
}

/// Get Help, for the person being helped: the code their helper reads out
/// and the helper's server, then Start; they're asked before the helper
/// sees anything, and can stop at any time. The other side of Help Someone.
class GetHelpScreen extends StatefulWidget {
  const GetHelpScreen({this.link, this.session, super.key});

  final String? link;

  /// For tests: a session with its seams filled in.
  final HelpSession? session;

  @override
  State<GetHelpScreen> createState() => _GetHelpScreenState();
}

class _GetHelpScreenState extends State<GetHelpScreen> with WidgetsBindingObserver {
  late final HelpSession _session = widget.session ?? HelpSession();
  final TextEditingController _server = TextEditingController();
  final TextEditingController _code = TextEditingController();
  final TextEditingController _message = TextEditingController();

  /// The ask the dialog shows (its code), while it's up.
  String? _askShown;
  BuildContext? _askContext;

  /// The Get Help screen that's open.
  static _GetHelpScreenState? _open;

  @override
  void initState() {
    super.initState();
    _open = this;
    WidgetsBinding.instance.addObserver(this);
    _session.addListener(_changed);
    if (widget.link case final link?) {
      unawaited(_session.check(link: link));
    }
    unawaited(_session.refreshControl());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The server the app is signed in to, as a start (a helper's usually
    // another's: typed over).
    if (_server.text.isEmpty) {
      final url = context.getInheritedWidgetOfExactType<AppScope>()?.server?.url;
      if (url != null) _server.text = url.replaceFirst(RegExp(r'^https://'), '');
    }
  }

  void _useLink(String link) {
    if (_session.stage == HelpStage.start || _session.stage == HelpStage.ready) {
      unawaited(_session.check(link: link));
    }
  }

  @override
  void dispose() {
    if (_open == this) _open = null;
    WidgetsBinding.instance.removeObserver(this);
    _session.removeListener(_changed);
    if (widget.session == null) _session.dispose();
    _server.dispose();
    _code.dispose();
    _message.dispose();
    super.dispose();
  }

  /// Back from Settings: control may have been turned on.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The conversation's Seen follows whether Periscope is in front.
    _session.chatInSight();
    if (state != AppLifecycleState.resumed) return;
    unawaited(_session.refreshControl());
    // Back in Periscope: what the notifications said is on screen now; and
    // back from turning a setting off, the ended page's list follows.
    if (HelpDevice.supported) unawaited(HelpDevice.clearAlerts());
    unawaited(_session.recheckAllowed());
  }

  /// Notifications off (Android 13 and later): where Stop is, and that
  /// nothing reaches the person in another app.
  Widget _notificationsOff(BuildContext context) {
    if (!_session.notificationsOff) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final c = PsColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Tk.s4),
      child: Text(context.l10n.getHelpNotificationsOff, style: t.bodyMedium?.copyWith(color: c.textSecondary)),
    );
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    final ask = _session.asking;
    final shown = _askShown;
    // The one asking gone, or another asking now: that question's over.
    if (shown != null && ask?.code != shown) {
      _askShown = null;
      final dialog = _askContext;
      if (dialog != null && dialog.mounted) Navigator.of(dialog).pop();
      return;
    }
    if (_session.stage == HelpStage.asking && ask != null && shown == null) {
      _askShown = ask.code;
      unawaited(_ask(ask.by, ask.code));
    }
  }

  Future<void> _ask(String by, String code) async {
    final l = context.l10n;
    final c = PsColors.of(context);
    final choice = await showPsDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Builder(
        builder: (ctx) {
          _askContext = ctx;
          return AlertDialog(
            title: DialogTitle(l.getHelpAskTitle(by)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(l.getHelpAskBody),
                const SizedBox(height: Tk.s2),
                Text(l.helpReportNoticeShort, style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: c.textFaint)),
                const SizedBox(height: Tk.s3),
                Semantics(
                  label: code,
                  child: Container(
                    padding: const EdgeInsets.all(Tk.s4),
                    decoration: BoxDecoration(
                      color: c.canvas,
                      borderRadius: BorderRadius.circular(Tk.radius),
                      border: Border.all(color: c.border),
                    ),
                    alignment: Alignment.center,
                    child: ExcludeSemantics(
                      child: Text(
                        code,
                        style: monoStyle(ctx, size: 30, color: c.accent).copyWith(fontWeight: FontWeight.w700, letterSpacing: 4),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(onPressed: () => Navigator.of(ctx).pop('no'), child: Text(l.getHelpDeny)),
              TextButton(onPressed: () => Navigator.of(ctx).pop('view'), child: Text(l.sessionViewOnly)),
              FilledButton(onPressed: () => Navigator.of(ctx).pop('yes'), child: Text(l.getHelpAllow)),
            ],
          );
        },
      ),
    );
    _askContext = null;
    // Closed because the ask went: nothing to answer; then any new one.
    if (_askShown != code) {
      if (mounted) _changed();
      return;
    }
    _askShown = null;
    await _session.answer(allow: choice == 'yes' || choice == 'view', viewOnly: choice == 'view', code: code);
  }

  bool get _active => switch (_session.stage) {
    HelpStage.waiting || HelpStage.asking || HelpStage.watching => true,
    _ => false,
  };

  Future<void> _leave() async {
    if (_active) await _session.end();
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return PopScope(
      canPop: !_active,
      // While helping, Back (the person's, or the helper's) goes to the app
      // behind, as it would; it never ends the session (Cancel and Stop
      // Sharing do).
      onPopInvokedWithResult: (popped, _) {
        if (!popped && HelpDevice.supported) unawaited(HelpDevice.toBack());
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l.helpGetHelpTitle)),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.all(Tk.s4),
                children: switch (_session.stage) {
                  HelpStage.start => _start(context),
                  HelpStage.ready => _ready(context),
                  HelpStage.waiting || HelpStage.asking => _waiting(context),
                  HelpStage.watching => _watching(context),
                  HelpStage.ended => _ended(context),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _error(BuildContext context) {
    final e = _session.error;
    if (e == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Tk.s3),
      child: Text(e, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: PsColors.of(context).danger)),
    );
  }

  Widget _busyLabel(String label) => _session.busy ? const SizedBox.square(dimension: 18, child: PsSpinner(strokeWidth: 2)) : Text(label);

  List<Widget> _start(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final c = PsColors.of(context);
    void go() => unawaited(_session.check(address: _server.text, code: _code.text));
    return <Widget>[
      Text(l.getHelpIntro, style: t.bodyLarge?.copyWith(color: c.textSecondary)),
      const SizedBox(height: Tk.s2),
      // The help page's words too: what the helper's server keeps (no
      // chat: a phone being helped has none).
      Text(l.helpReportNoticeShort, style: t.bodySmall?.copyWith(color: c.textFaint)),
      const SizedBox(height: Tk.s5),
      LabeledField(label: l.helpCodeField, child: TextField(
        controller: _code,
        keyboardType: TextInputType.number,
        autofocus: true,
        inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]')), LengthLimitingTextInputFormatter(11)],
        style: monoStyle(context, size: 22).copyWith(letterSpacing: 3),
        decoration: InputDecoration(hintText: '000 000 000'),
        textInputAction: TextInputAction.next,
      )),
      const SizedBox(height: Tk.s3),
      LabeledField(label: l.getHelpServer, child: TextField(
        controller: _server,
        keyboardType: TextInputType.url,
        autocorrect: false,
        decoration: InputDecoration(hintText: l.getHelpServerHint),
        onSubmitted: (_) => go(),
      )),
      _error(context),
      const SizedBox(height: Tk.s4),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton(onPressed: _session.busy ? null : go, child: _busyLabel(l.commonContinue)),
      ),
    ];
  }

  /// Whether the helper may tap and type, with the way to change it.
  Widget _control(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final c = PsColors.of(context);
    final on = _session.controlOn;
    return Container(
      padding: const EdgeInsets.all(Tk.s4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(PsIcons.handTap, color: on ? c.accent : c.textSecondary),
              const SizedBox(width: Tk.s3),
              Expanded(child: Text(l.getHelpControlTitle, style: t.titleSmall)),
            ],
          ),
          const SizedBox(height: Tk.s2),
          Text(on ? l.getHelpControlOn : l.getHelpControlOff, style: t.bodyMedium?.copyWith(color: c.textSecondary)),
          if (!on && HelpDevice.supported) ...<Widget>[
            if (_session.callBlocksControl) ...<Widget>[
              const SizedBox(height: Tk.s3),
              Text(l.getHelpControlCall, style: t.bodyMedium?.copyWith(color: c.textPrimary, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: Tk.s3),
            OutlinedButton.icon(onPressed: () => unawaited(HelpDevice.openControlSettings()), icon: const Icon(PsIcons.gear, size: 18), label: Text(l.getHelpControlOpen)),
            const SizedBox(height: Tk.s2),
            Text(l.getHelpControlRestricted, style: t.bodySmall?.copyWith(color: c.textFaint)),
          ],
        ],
      ),
    );
  }

  Widget _heading(BuildContext context, IconData icon, String title, String body, {bool mark = false}) {
    final t = Theme.of(context).textTheme;
    final c = PsColors.of(context);
    return Column(
      children: <Widget>[
        const SizedBox(height: Tk.s4),
        if (mark)
          const PeriscopeMark(size: 84, animate: true)
        else
          Container(
            padding: const EdgeInsets.all(Tk.s3),
            decoration: BoxDecoration(color: c.accentMuted, shape: BoxShape.circle),
            child: Icon(icon, size: 28, color: c.accent),
          ),
        const SizedBox(height: Tk.s4),
        Text(title, style: t.headlineSmall, textAlign: TextAlign.center),
        const SizedBox(height: Tk.s2),
        Text(
          body,
          style: t.bodyLarge?.copyWith(color: c.textSecondary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Tk.s5),
      ],
    );
  }

  List<Widget> _ready(BuildContext context) {
    final l = context.l10n;
    final who = _session.inviter ?? l.getHelpSomeone;
    return <Widget>[
      _heading(context, PsIcons.headset, l.helpFromTitle(who), l.getHelpReadyBody(who)),
      _control(context),
      _error(context),
      const SizedBox(height: Tk.s4),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(l.commonCancel)),
          const SizedBox(width: Tk.s2),
          FilledButton(onPressed: _session.busy ? null : () => unawaited(_session.begin()), child: _busyLabel(l.getHelpStart)),
        ],
      ),
    ];
  }

  List<Widget> _waiting(BuildContext context) {
    final l = context.l10n;
    final who = _session.inviter ?? l.getHelpSomeone;
    return <Widget>[
      _heading(context, PsIcons.headset, l.getHelpWaitingTitle(who), l.getHelpWaitingBody, mark: true),
      _notificationsOff(context),
      _control(context),
      const SizedBox(height: Tk.s4),
      // Written before they're in: it waits, and goes when they join.
      _chat(context, who),
      const SizedBox(height: Tk.s4),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(onPressed: () => unawaited(_leave()), child: Text(l.commonCancel)),
      ),
    ];
  }

  /// The conversation with the helper, as a session's chat: names and
  /// times, multi-line, and what's written with nobody watching waiting.
  Widget _chat(BuildContext context, String who) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final last = _session.lastWatcher;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 96, maxHeight: 320),
            child: ChatThread(
              controller: _session.chat,
              empty: l.getHelpNoChat,
              waiting: last == null ? l.chatWaitingSomeone : l.chatWaitingFor(last),
              shrinkWrap: true,
              padding: const EdgeInsets.all(Tk.s3),
            ),
          ),
          Divider(height: 1, color: c.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s3, 10, Tk.s3, Tk.s3),
            child: ChatComposer(
              controller: _session.chat,
              hint: l.chatMessageTo(_session.watcher ?? who),
              text: _message,
              onSend: _session.say,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _watching(BuildContext context) {
    final l = context.l10n;
    final by = _session.watcher ?? l.getHelpSomeone;
    return <Widget>[
      _heading(context, PsIcons.screencast, l.getHelpWatchingTitle(by), '${l.getHelpWatchingBody} ${_session.canControl ? l.getHelpWatchingControl : l.getHelpWatchingViewOnly}'),
      // Turning control on is no use to a helper let in only to watch.
      if (!_session.controlOn && !_session.viewOnly) ...<Widget>[_control(context), const SizedBox(height: Tk.s4)],
      // Without control, pointing is how they show where to tap.
      if (!_session.canControl && !_session.canPoint && HelpDevice.supported) ...<Widget>[_point(context, by), const SizedBox(height: Tk.s4)],
      _chat(context, by),
      if (_session.canShareSound) ...<Widget>[
        const SizedBox(height: Tk.s4),
        _sound(context, by),
      ],
      if (_session.canShareFiles || _session.canChooseFiles || _session.received.isNotEmpty || _session.transfers.isNotEmpty) ...<Widget>[
        const SizedBox(height: Tk.s4),
        _files(context, by),
      ],
      const SizedBox(height: Tk.s5),
      FilledButton.icon(style: dangerButtonStyle(context), onPressed: () => unawaited(_leave()), icon: const Icon(PsIcons.stopFill, size: 18), label: Text(l.getHelpStopSharing)),
    ];
  }

  /// Letting the helper point (Display Over Other Apps), while they can't
  /// tap.
  Widget _point(BuildContext context, String by) {
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final c = PsColors.of(context);
    return Container(
      padding: const EdgeInsets.all(Tk.s4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(PsIcons.cursorClick, color: c.textSecondary),
              const SizedBox(width: Tk.s3),
              Expanded(child: Text(l.getHelpPointTitle(by), style: t.titleSmall)),
            ],
          ),
          const SizedBox(height: Tk.s2),
          Text(l.getHelpPointBody(by), style: t.bodyMedium?.copyWith(color: c.textSecondary)),
          const SizedBox(height: Tk.s3),
          OutlinedButton.icon(onPressed: () => unawaited(HelpDevice.openPointSettings()), icon: const Icon(PsIcons.gear, size: 18), label: Text(l.getHelpPointOpen)),
        ],
      ),
    );
  }

  /// The phone's sound, shared with the helper or not (off at first).
  Widget _sound(BuildContext context, String by) {
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final c = PsColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: SwitchListTile(
        value: _session.soundOn,
        onChanged: (on) => unawaited(_session.setSound(on)),
        secondary: Icon(_session.soundOn ? PsIcons.speakerHigh : PsIcons.speakerSlash, color: _session.soundOn ? c.accent : c.textSecondary),
        title: Text(l.getHelpSoundTitle),
        subtitle: Text(
          _session.soundDenied ? l.getHelpSoundDenied : l.getHelpSoundBody(by),
          style: t.bodySmall?.copyWith(color: _session.soundDenied ? c.danger : c.textSecondary),
        ),
      ),
    );
  }

  /// Files the helper sent (saved in Downloads, each to open), and sharing
  /// some back.
  Widget _files(BuildContext context, String by) {
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final c = PsColors.of(context);
    return Container(
      padding: const EdgeInsets.all(Tk.s4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(PsIcons.folderOpen, color: c.textSecondary),
              const SizedBox(width: Tk.s3),
              Expanded(child: Text(l.getHelpFilesTitle, style: t.titleSmall)),
            ],
          ),
          const SizedBox(height: Tk.s2),
          Text(l.getHelpFilesHint(by), style: t.bodyMedium?.copyWith(color: c.textSecondary)),
          // How much of the phone they reach: the person's choice.
          if (_session.canChooseFiles && !_session.viewOnly) ...<Widget>[
            const SizedBox(height: Tk.s3),
            Text(l.getHelpFilesReach(by), style: t.labelLarge),
            RadioGroup<HelpFilesScope>(
              groupValue: _session.storageWanted ?? _session.filesScope,
              onChanged: (v) {
                if (v != null) unawaited(_session.setFilesScope(v));
              },
              child: Column(
                children: <Widget>[
                  RadioListTile<HelpFilesScope>(
                    contentPadding: EdgeInsets.zero,
                    value: HelpFilesScope.picked,
                    title: Text(l.getHelpFilesPicked),
                    subtitle: Text(l.getHelpFilesPickedBody),
                  ),
                  RadioListTile<HelpFilesScope>(
                    contentPadding: EdgeInsets.zero,
                    value: HelpFilesScope.browse,
                    title: Text(l.getHelpFilesBrowse),
                    subtitle: Text(l.getHelpFilesBrowseBody),
                  ),
                  RadioListTile<HelpFilesScope>(
                    contentPadding: EdgeInsets.zero,
                    value: HelpFilesScope.change,
                    title: Text(l.getHelpFilesChange),
                    subtitle: Text(l.getHelpFilesChangeBody),
                  ),
                ],
              ),
            ),
            if (_session.storageWanted != null)
              Text(l.getHelpFilesStorageAsk, style: t.bodyMedium?.copyWith(color: c.textPrimary, fontWeight: FontWeight.w600)),
          ],
          // Everything sent and fetched, as it happens; a file on its way
          // with how far it's come, and Stop.
          for (final f in _session.received)
            _fileRow(
              context,
              name: f.name,
              icon: f.fetched ? PsIcons.uploadSimple : PsIcons.downloadSimple,
              going: f.stopped ? null : _session.transfer(f.id),
              status: f.stopped
                  ? (f.fetched ? l.getHelpFilesStoppedFetched(by) : l.getHelpFilesStoppedSent)
                  : _session.transfer(f.id) != null
                  ? l.getHelpFilesDownloading(by)
                  : f.fetched
                  ? l.getHelpFilesFetched(by)
                  : (f.uri == null && !f.saving ? l.getHelpFilesNotSaved : l.getHelpFilesSent(by)),
              open: !f.fetched && f.uri != null ? () => unawaited(_session.open(f)) : null,
            ),
          // Files coming in: listed once whole (above), till then here.
          for (final x in _session.transfers.where((x) => x.incoming))
            _fileRow(context, name: x.name, icon: PsIcons.downloadSimple, going: x, status: l.getHelpFilesSending(by)),
          if (_session.canShareFiles) ...<Widget>[
            const SizedBox(height: Tk.s3),
            OutlinedButton.icon(
              onPressed: () => unawaited(_session.shareFiles()),
              icon: const Icon(PsIcons.uploadSimple, size: 18),
              label: Text(l.getHelpFilesShare(by)),
            ),
          ],
        ],
      ),
    );
  }

  /// One file in the Files card: what it is, what's become of it, and while
  /// it's on its way ([going]) how far it's come and Stop.
  Widget _fileRow(
    BuildContext context, {
    required String name,
    required IconData icon,
    required String status,
    HelpTransfer? going,
    VoidCallback? open,
  }) {
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final c = PsColors.of(context);
    final size = going?.size;
    return Padding(
      padding: const EdgeInsets.only(top: Tk.s2),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 18, color: c.textSecondary),
          const SizedBox(width: Tk.s2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(name, overflow: TextOverflow.ellipsis),
                Text(status, style: t.bodySmall?.copyWith(color: c.textFaint)),
                if (going != null) ...<Widget>[
                  const SizedBox(height: Tk.s1),
                  size == null || size == 0 ? const PsLoadingBar(height: 3) : LinearProgressIndicator(minHeight: 3, value: (going.done / size).clamp(0.0, 1.0)),
                  const SizedBox(height: Tk.s1),
                  Text(
                    size == null ? formatBytes(going.done) : l.fileClipBytes(formatBytes(going.done), formatBytes(size)),
                    style: monoStyle(context, size: 12, color: c.textFaint),
                  ),
                ],
              ],
            ),
          ),
          if (going != null)
            Tooltip(
              message: l.getHelpFilesStopFile(name),
              child: TextButton(onPressed: () => _session.stopTransfer(going.id), child: Text(l.getHelpFilesStop)),
            )
          else if (open != null)
            TextButton(onPressed: open, child: Text(l.getHelpFilesOpen)),
        ],
      ),
    );
  }

  List<Widget> _ended(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final c = PsColors.of(context);
    final who = _session.inviter ?? l.getHelpSomeone;
    // What Periscope may still do that Android won't let it turn off
    // itself: each named, with the setting that turns it off.
    final still = _session.stillAllowed;
    Widget row(String name, Future<void> Function() open) => Padding(
      padding: const EdgeInsets.only(top: Tk.s2),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(name, style: t.bodyMedium)),
          OutlinedButton(onPressed: () => unawaited(open()), child: Text(l.getHelpTurnOff)),
        ],
      ),
    );
    return <Widget>[
      _heading(context, PsIcons.checkCircle, l.getHelpEndedTitle, _session.endedByHelper ? l.getHelpEndedHelper(who) : l.getHelpEndedHere),
      if (still.isNotEmpty) ...<Widget>[
        Text(l.getHelpStillAllowed, style: t.bodyMedium?.copyWith(color: c.textSecondary)),
        if (still.contains('control')) row(l.getHelpStillControl, HelpDevice.openControlSettings),
        if (still.contains('allFiles')) row(l.getHelpStillAllFiles, HelpDevice.openAllFilesSettings),
        if (still.contains('overlay')) row(l.getHelpStillOverlay, HelpDevice.openPointSettings),
        const SizedBox(height: Tk.s5),
      ],
      Align(
        alignment: Alignment.center,
        child: FilledButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(l.manageDone)),
      ),
    ];
  }
}
