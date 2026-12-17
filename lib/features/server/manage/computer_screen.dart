import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/widgets/route_front.dart';
import '../../../core/widgets/periscope_mark.dart';

import 'package:flutter/services.dart';

import '../../../app/app_scope.dart';
import '../../../core/format.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../../backup/host_mirror.dart';
import '../../hosts/data/tags.dart';
import '../../hosts/model/host.dart';
import '../../hosts/ui/os_badge.dart';
import '../../hosts/ui/status_dot.dart';
import '../../power/power.dart';
import '../../power/power_sheet.dart';
import '../../power/restart_wait.dart';
import '../../sessions/session_manager.dart';
import '../../wake/wake_dialog.dart';
import '../../wake/wake_job.dart';
import '../../wake/wake_via_picker.dart';
import '../periscope_server.dart';
import 'activity_export.dart';
import 'activity_export_dialog.dart';
import 'events.dart';
import 'agent_logs.dart';
import 'agent_update.dart';
import 'about_facts.dart';
import 'ping_view.dart';
import 'manage_common.dart';
import 'recordings_screen.dart' show RecordingsScreen;
import 'computer_bulk.dart';
import 'run_command.dart';
import 'run_command_sheet.dart';
import 'share_folder.dart';
import '../../../core/widgets/ps_select.dart';
import '../../../core/widgets/pill_choice.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/spinner.dart';
import '../../../core/widgets/loading_bar.dart';
import '../../../core/widgets/dialog_motion.dart';
import '../../notes/leave_note_dialog.dart';
import '../../notes/note_logic.dart';
import '../../notes/notes_left.dart';

/// One computer: what it is, who can reach it and how, and what its owner
/// or an admin can do (rename, tag, share, wake, update, log, remove).
class ComputerScreen extends StatefulWidget {
  const ComputerScreen(this.id, {super.key});
  final int id;

  @override
  State<ComputerScreen> createState() => _ComputerScreenState();
}

class _ComputerScreenState extends State<ComputerScreen>
    with ServerLoader<ComputerScreen, Map<String, Object?>> {
  bool _allHistory = false;
  bool _busy = false;
  Timer? _poll;
  // Leave a Note: the list told to load again after one's left, and the
  // agent's word on notes ('ok', 'update', 'cant'), as the web's page.
  int _notesBump = 0;
  String _notesAgent = 'ok';

  @override
  void initState() {
    super.initState();
    // Kept current while it's in sight, as the web's page: every 5 s, and
    // each second while an update or a driver install is under way, so each
    // step shows.
    _poll = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _ticks++;
      // Not while the app is in the background, nor under another page
      // (the web page waits in a hidden tab too).
      // (Not yet told, as at the start: in front, as the server's list.)
      final state = WidgetsBinding.instance.lifecycleState;
      final shown =
          (state == null || state == AppLifecycleState.resumed) &&
          routeInFront(context);
      final fast =
          _running(data) ||
          (AppScope.of(context).server?.updatingAgent(widget.id) ?? false);
      if (shown && (fast || _ticks % 5 == 0) && !_loading) {
        _loading = true;
        unawaited(reload().whenComplete(() => _loading = false));
      }
    });
  }

  int _ticks = 0;
  bool _loading = false;

  /// The page, taken back to its top when a restart starts, where the
  /// Restarting banner is.
  final _scroll = ScrollController();

  @override
  void dispose() {
    _poll?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  static bool _running(Map<String, Object?>? d) {
    if (d == null) return false;
    final u = d['update'];
    bool installing(Object? c) =>
        c is Map && c['state'] != 'done' && c['state'] != 'failed';
    return (u is Map && u['state'] != 'failed' && d['agent'] == 'behind') ||
        installing(d['controller_support']) ||
        installing(d['display_support']) ||
        // Restarting: each second, so each step shows.
        restartWaiting((d['restart'] as Map?)?.cast<String, Object?>());
  }

  PeriscopeServer get _server => AppScope.of(context).server!;

  @override
  Future<Map<String, Object?>> fetch() async =>
      ((await _server.api('GET', '/devices/${widget.id}')) as Map)
          .cast<String, Object?>();

  Future<bool> _patch(Map<String, Object> change) async {
    final ok = await attempt(
      context,
      () => _server.api('PATCH', '/devices/${widget.id}', body: change),
      done: context.l10n.manageSaved,
    );
    if (ok) await reload();
    return ok;
  }

  /// Sets the host this person wakes it through (its Wake Through), or with
  /// null the automatic choice. Theirs alone, kept by the server.
  Future<void> _setWakeVia(String? via) async {
    await attempt(
      context,
      () => _server.api(
        'PUT',
        '/devices/${widget.id}/wake-via',
        body: <String, Object?>{'via': via},
      ),
      done: context.l10n.manageSaved,
    );
    // Either way, what the server holds now (a refused one goes back).
    await reload();
  }

  /// The hosts it can be woken through: this device's own SSH hosts the
  /// server holds too (a Wake Through names one of the person's hosts there).
  List<Host> _wakeViaHosts() {
    final scope = AppScope.of(context);
    final shared = scope.shared;
    return scope.hosts.hosts
        .where(
          (h) =>
              h.protocol == Protocol.ssh &&
              MirrorHost.mirrors(h) &&
              (shared == null || shared.isMirrored(h.id)),
        )
        .toList();
  }

  Future<void> _rename() async {
    final l = context.l10n;
    final name = await askText(
      context,
      title: l.deviceNameTitle,
      label: l.deviceName,
      initial: data!['name'] as String,
      maxLength: 64,
    );
    if (name != null) await _patch({'name': name});
  }

  Future<void> _regroup() async {
    final l = context.l10n;
    final group = await askText(
      context,
      title: l.deviceGroupTitle,
      label: l.deviceGroup,
      initial: data!['group'] as String? ?? '',
      maxLength: 40,
    );
    if (group != null) await _patch({'group': group});
  }

  List<String> get _tags =>
      (data!['tags'] as List? ?? const <Object?>[]).cast<String>();

  Future<void> _dropTag(String tag) =>
      _patch({'tags': _tags.where((t) => t != tag).toList()});

  Future<void> _notes() async {
    final l = context.l10n;
    final notes = await askText(
      context,
      title: l.deviceNotesEdit,
      label: l.deviceNotes,
      initial: data!['notes'] as String? ?? '',
      maxLength: 4000,
      maxLines: 6,
      allowEmpty: true,
      // Saved from the dialog: one that didn't save stays open with why,
      // the notes as typed, as the web console's.
      save: (v) async {
        try {
          await _server.api(
            'PATCH',
            '/devices/${widget.id}',
            body: <String, Object>{'notes': v},
          );
          return null;
        } on ServerException catch (e) {
          return e.message;
        }
      },
    );
    if (notes == null || !mounted) return;
    ScaffoldMessenger.maybeOf(context)?.toast(l.manageSaved);
    await reload();
  }

  /// Wakes it as a saved host is woken: asked first if that's on, then the
  /// waking dialog until its agent is back online; closed early, the page
  /// watches on and says when it's up.
  /// [connect]: Wake and Connect, which connects once it's up.
  Future<void> _wake({bool connect = false}) async {
    final name = data!['name'] as String;
    if (!await confirmWake(context, name, thenConnect: connect)) return;
    if (!mounted) return;
    final outcome = await showWake(
      context,
      () => ServerWakeJob.of(
        context,
        widget.id,
        name,
        wakeVia: data!['wake_via'] as String?,
      ),
      connecting: connect,
    );
    if (!mounted) return;
    switch (outcome) {
      case WakeOutcome.connect:
        await _connect();
      case WakeOutcome.awake:
        await reload();
      case WakeOutcome.waiting:
        unawaited(_watchWake(name));
      case WakeOutcome.closed:
        break;
    }
  }

  /// Watching for it after a wake whose dialog was closed early.
  bool _waking = false;

  /// Checks every couple of seconds until its agent is back (then says so,
  /// with Connect) or a minute and a half goes by (then says it hasn't, with
  /// Wake Again), as the host list does.
  Future<void> _watchWake(String name) async {
    if (_waking) return;
    setState(() => _waking = true);
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final server = _server;
    var up = false;
    final until = DateTime.now().add(const Duration(seconds: 90));
    while (mounted && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(seconds: 2));
      try {
        final d = await server.api('GET', '/devices/${widget.id}');
        up = d is Map && d['online'] == true;
      } on ServerException {
        up = false;
      }
      if (up) break;
    }
    if (!mounted) return;
    setState(() => _waking = false);
    await reload();
    if (!mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showPsSnackBar(
      up
          ? toastBar(
              context,
              l.hostsAwake(name),
              action: SnackBarAction(
                label: l.commonConnect,
                onPressed: () => unawaited(_connect()),
              ),
            )
          : toastBar(
              context,
              l.hostsNotAwake(name),
              error: true,
              duration: const Duration(seconds: 10),
              action: SnackBarAction(
                label: l.hostsWakeAgain,
                onPressed: () => unawaited(_wake()),
              ),
            ),
    );
  }

  /// This computer as the host list has it (for its system's logo, and to
  /// open a session to it).
  Host? _host() => _server.hosts
      .where((h) => h.id == '${PeriscopeServer.hostPrefix}${widget.id}')
      .firstOrNull;

  /// Leave a Note, for whoever uses it: kept by the server until its agent
  /// shows it, even while it's offline or asleep.
  Future<void> _leaveNote() async {
    final l = context.l10n;
    final d = data!;
    final host = d['name'] as String;
    final gap = noteGapKey(_notesAgent);
    final left = await showLeaveNote(
      context,
      host: host,
      gapKey: gap,
      leave: (text) => leaveNoteOn(_server, widget.id, text, l.noteFailed),
    );
    if (!left || !mounted) return;
    ScaffoldMessenger.maybeOf(context)?.toast(
      d['online'] == true && gap == null
          ? l.noteLeft(host)
          : l.noteLeftOffline(host),
    );
    setState(() => _notesBump++);
  }

  /// Its files, as Files opens a computer's (the session view comes
  /// forward over this page).
  Future<void> _openFiles() async {
    final host = _host();
    if (host != null) {
      AppScope.of(context).sessions.open(host, SessionKind.files);
    }
  }

  /// Opens its desktop, as Connect on the host list does (the session view
  /// comes forward over this page).
  Future<void> _connect() async {
    final scope = AppScope.of(context);
    final server = _server;
    Host? find() => server.hosts
        .where((h) => h.id == '${PeriscopeServer.hostPrefix}${widget.id}')
        .firstOrNull;
    var host = find();
    if (host == null || !(server.deviceFor(host)?.online ?? false)) {
      await server.refresh();
      host = find();
    }
    if (host != null) scope.sessions.open(host, SessionKind.desktop);
  }

  Future<void> _update() async {
    setState(() => _busy = true);
    await updateComputerAgent(context, _server, widget.id);
    if (mounted) setState(() => _busy = false);
  }

  bool _upgradeUnderWay(Map<String, dynamic> d) => const <String>{
    'sent',
    'asking',
  }.contains((d['upgrade'] as Map?)?['state']);

  /// Upgrade to Full Access: the person's agent becomes the service, once
  /// someone at the computer approves Windows' prompt (the web console's
  /// computer page has the same).
  Future<void> _upgrade() async {
    final l = context.l10n;
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => _server.api('POST', '/devices/${widget.id}/upgrade'),
      done: l.deviceUpgradeAsked,
    );
    if (ok) await reload();
    if (mounted) setState(() => _busy = false);
  }

  /// Power: Sleep, Restart or Shut Down through the computer's own agent
  /// (or over SSH while that can't be asked), in the panel its card opens.
  /// Run Command here, or a recent run shown again ([run]); the page is
  /// current again once it's closed.
  Future<void> _runCommand({int? run}) async {
    await showRunCommand(
      context,
      _server,
      devices: <(int, String)>[(widget.id, '${data!['name']}')],
      run: run,
    );
    if (mounted) await reload();
  }

  Future<void> _power() async {
    final device = _server.devices
        .where((x) => x.id == widget.id)
        .firstOrNull;
    final host = _server.hosts
        .where((h) => h.id == '${PeriscopeServer.hostPrefix}${widget.id}')
        .firstOrNull;
    if (device == null || host == null) return;
    final done = await showPower(context, host, device: device);
    if (done != null && mounted) await reload();
    // Restarting: its banner is at the top.
    if ((done == PowerAction.restart || done == PowerAction.restartSafe) &&
        mounted &&
        _scroll.hasClients) {
      unawaited(
        _scroll.animateTo(0, duration: Tk.move, curve: Tk.ease),
      );
    }
  }

  /// Installs or updates the driver game controllers need on Windows, only
  /// when asked here.
  Future<void> _controllerSupport() async {
    final l = context.l10n;
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => _server.api('POST', '/devices/${widget.id}/controller-support'),
      done: l.deviceControllerSupportAsked,
    );
    if (ok) await reload();
    if (mounted) setState(() => _busy = false);
  }

  /// Installs or updates the virtual display driver on Windows, the same way.
  Future<void> _displaySupport() async {
    final l = context.l10n;
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => _server.api('POST', '/devices/${widget.id}/display-support'),
      done: l.deviceVirtualDisplayAsked,
    );
    if (ok) await reload();
    if (mounted) setState(() => _busy = false);
  }

  /// Whether whoever's at the computer is told who connects and leaves (its
  /// agent keeps it; the web page has the same).
  Future<void> _connectionNotices(bool on) async {
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => _server.api(
        'POST',
        '/devices/${widget.id}/connection-notices',
        body: <String, Object>{'on': on},
      ),
    );
    if (ok) {
      // Its agent answers with what it can do, the setting in it.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      await reload();
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Lock on Disconnect, as this computer's default (its agent keeps it;
  /// the web page has the same); each session can change it.
  Future<void> _lockOnLeave(bool on) async {
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => _server.api(
        'POST',
        '/devices/${widget.id}/lock-on-disconnect',
        body: <String, Object>{'on': on},
      ),
    );
    if (ok) {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      await reload();
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Detailed logging: 'off', for an 'hour', or kept on ('keep').
  Future<void> _diagnostics(String choice) async {
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => _server.api(
        'POST',
        '/devices/${widget.id}/diagnostics',
        body: <String, Object>{'on': choice != 'off', 'keep': choice == 'keep'},
      ),
    );
    if (ok) await reload();
    if (mounted) setState(() => _busy = false);
  }

  /// The agent's logs (one for each session), each in a viewer that
  /// fetches it once, to read, copy or save.
  Future<void> _log() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AgentLogsScreen(
          id: widget.id,
          name: data!['name'] as String? ?? '',
        ),
      ),
    );
    // Fetching it is in its history.
    if (mounted) await reload();
  }

  Future<void> _share() async {
    final saved = await showPsDialog<bool>(
      context: context,
      builder: (_) => _ShareDialog(_server, data!),
    );
    if (saved == true) await reload();
  }

  /// "Asleep, last seen 16 min ago", as the web's page says it: just now
  /// and yesterday in lower case mid-sentence, a date as it's written.
  static String _seen(AppLocalizations l, String status, int? unix) {
    if (unix == null) return status;
    final ago = timeAgo(DateTime.fromMillisecondsSinceEpoch(unix * 1000), l);
    final when = ago == l.timeJustNow || ago == l.timeYesterday
        ? ago.toLowerCase()
        : ago;
    return l.computerStatusSeen(status, when);
  }

  Future<void> _endHelp() async {
    if (await endHelpSession(
          context,
          _server,
          widget.id,
          data!['name'] as String,
        ) &&
        mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _remove() async {
    if (await removeComputer(
          context,
          _server,
          widget.id,
          data!['name'] as String,
          online: data!['online'] == true,
        ) &&
        mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final d = data;
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, box) {
          final pad = pagePadding(context, box.maxWidth);
          if (d == null) {
            // Loading or failed: the way back stays, as the web's page.
            return Padding(
              padding: pad,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  BackLink(
                    label: l.navHosts,
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(height: Tk.s4),
                  LoadState(
                    error: loadError,
                    padded: false,
                    onRetry: () => unawaited(reload()),
                  ),
                ],
              ),
            );
          }
          Widget? head;
          final about = <Widget>[];
          final settings = <Widget>[];
          for (final w in _groups(context, l, d)) {
            switch ((w.key as ValueKey<String>?)?.value) {
              case 'head':
                head = w;
              case final String k when k.startsWith('about:'):
                about.add(w);
              default:
                settings.add(w);
            }
          }
          // A reload that failed: said over what it last showed, as the
          // web's page.
          final failed = loadError == null
              ? null
              : LoadErrorBanner(
                  error: loadError!,
                  onRetry: () => unawaited(reload()),
                );
          // Wide: Settings on the left, what it is on the right. A phone:
          // what it is first, then its settings.
          final wide = box.maxWidth >= 1000;
          return SingleChildScrollView(
            controller: _scroll,
            padding: pad,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ?head,
                ?failed,
                // Restarted through Power: the steps, then Connect once
                // it's back (restart_wait.dart; the web's page the same).
                if ((d['restart'] as Map?)?.cast<String, Object?>()
                    case final restart?) ...<Widget>[
                  RestartBanner(
                    host: d['name'] as String,
                    restart: restart,
                    onConnect: () => unawaited(_connect()),
                  ),
                  const SizedBox(height: Tk.s4),
                ],
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(child: Column(children: settings)),
                      const SizedBox(width: Tk.s5),
                      Expanded(child: Column(children: about)),
                    ],
                  )
                else ...<Widget>[...about, ...settings],
              ],
            ),
          );
        },
      ),
    );
  }

  String _agentLabel(AppLocalizations l, String? state) => switch (state) {
    'current' => l.agentCurrent,
    'behind' => l.agentBehind,
    'no-build' => l.agentNoBuild,
    _ => l.agentUnknown,
  };

  List<Widget> _groups(
    BuildContext context,
    AppLocalizations l,
    Map<String, Object?> d,
  ) {
    final colors = PsColors.of(context);
    final manage = d['manage'] == true;
    final admin = _server.role == 'admin';
    final temporary = d['temporary'] == true;
    final online = d['online'] == true;
    // An agent update: under way, or failed (the web's button says so).
    final updateState = (d['update'] as Map?)?['state'];
    final updateFailed = updateState == 'failed';
    final updating = updateRunning(
      (d['update'] as Map?)?.cast<String, Object?>(),
      updating: _server.updatingAgent(widget.id),
    );
    final viewer = d['viewer'] as String?;
    final about = (d['about'] as Map?)?.cast<String, Object?>() ?? const {};
    final machine = (d['machine'] as Map?)?.cast<String, Object?>();
    final windows = about['id'] == 'windows';
    final diagnostics = d['diagnostics_keep'] == true
        ? 'keep'
        : d['diagnostics_until'] != null
        ? 'hour'
        : 'off';
    final tags = _tags;
    final shared = (d['shared_names'] as List? ?? const <Object?>[])
        .cast<String>();

    final addresses = (machine?['addresses'] as List? ?? const <Object?>[]);
    final history = (d['history'] as List? ?? const <Object?>[]);
    final recent = <Map<String, Object?>>[
      for (final r in (d['recent_commands'] as List?) ?? const <Object?>[])
        (r as Map).cast<String, Object?>(),
    ];
    // Woken by a MAC it reported, so whoever may wake it picks how.
    final wakeable = addresses.any(
      (a) =>
          a is Map &&
          a['mac'] != null &&
          (a['kind'] == 'wired' || a['kind'] == 'wifi'),
    );
    final wakeVia = d['wake_via'] as String?;
    final viaHosts = manage && wakeable ? _wakeViaHosts() : const <Host>[];

    final host = _host();
    final status = online
        ? (viewer != null ? l.computerInUse(viewer) : l.computerOnline)
        : _waking
        ? l.statusWaking
        : _seen(
            l,
            d['can_wake'] == true ? l.statusAsleep : l.computerOffline,
            (d['last_seen'] as num?)?.toInt(),
          );
    final t = Theme.of(context).textTheme;
    final files =
        online &&
        about['files'] == true &&
        d['access'] == 'unattended' &&
        !temporary;
    final canWake = !online && d['can_wake'] == true && manage;

    return <Widget>[
      // Its name and how it's doing, then the ways in, as the web's page:
      // the page header every page has, its way back above it.
      KeyedSubtree(
        key: const ValueKey<String>('head'),
        child: PageHeader(
          back: BackLink(
            label: l.navHosts,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          leading: host?.os != null
              ? OsBadge(os: host!.os!, size: 56)
              // A computer with the agent, of no known system: its kind.
              : PeriscopeMark(size: 40, color: colors.textSecondary),
          title: d['name'] as String,
          titleTrailing: manage && !temporary
              // Rename, as the web's page says it (its name for a screen
              // reader).
              ? Semantics(
                  label: l.deviceRenameNamed(d['name'] as String),
                  excludeSemantics: true,
                  button: true,
                  child: IconButton(
                    tooltip: l.commonRename,
                    icon: const Icon(PsIcons.pencilSimple, size: 18),
                    onPressed: () => unawaited(_rename()),
                  ),
                )
              : null,
          introWidget: Row(
            children: <Widget>[
              // In Use's ring, and breathing while it's woken, as
              // the web's page.
              StatusDot(
                status: online
                    ? Reachability.reachable
                    : _waking || d['can_wake'] == true
                    ? Reachability.sleeping
                    : Reachability.unreachable,
                size: 9,
                announce: false,
                inUse: online && viewer != null,
                pulse: !online && _waking,
              ),
              const SizedBox(width: Tk.s2),
              Flexible(
                child: Text(
                  status,
                  style: t.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: online
                        ? colors.reachable
                        : _waking || d['can_wake'] == true
                        ? colors.sleeping
                        : colors.textSecondary,
                  ),
                ),
              ),
              // Started in Safe Mode: Power has Restart Normally (the
              // web's page the same).
              if (d['safe_mode'] == true) ...<Widget>[
                const SizedBox(width: Tk.s2),
                SafeModeChip(
                  host: d['name'] as String,
                  onTap: manage && !temporary ? () => unawaited(_power()) : null,
                ),
              ],
              // As the web's page marks it.
              if (temporary) ...<Widget>[
                const SizedBox(width: Tk.s2),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Tk.s2,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.accentMuted,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    l.computerHelpSession,
                    style: t.labelSmall?.copyWith(
                      color: colors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
          below: Wrap(
            spacing: Tk.s2,
            runSpacing: Tk.s2,
            children: <Widget>[
              if (online)
                FilledButton.icon(
                  onPressed: () => unawaited(_connect()),
                  icon: const Icon(PsIcons.plugsConnected, size: 18),
                  label: Text(l.commonConnect),
                )
              else if (canWake)
                FilledButton.icon(
                  onPressed: _busy || _waking
                      ? null
                      : () => unawaited(_wake(connect: true)),
                  icon: const Icon(PsIcons.lightning, size: 18),
                  label: Text(l.hostsWakeAndConnect),
                )
              else ...<Widget>[
                FilledButton.icon(
                  onPressed: null,
                  icon: const Icon(PsIcons.plugsConnected, size: 18),
                  label: Text(l.commonConnect),
                ),
                // Asleep, but not this person's to wake (only its owner or an
                // admin may): said, as the web's page says it.
                if (d['can_wake'] == true && !manage)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Tk.s2),
                    child: Text(
                      switch ('${d['owner'] ?? ''}'.trim()) {
                        '' => l.computerWakeByOwnerNoName,
                        final owner => l.computerWakeByOwner(owner),
                      },
                      style: t.bodySmall?.copyWith(color: colors.textSecondary),
                    ),
                  ),
              ],
              if (files)
                OutlinedButton.icon(
                  onPressed: () => unawaited(_openFiles()),
                  icon: const Icon(PsIcons.folderOpen, size: 18),
                  label: Text(l.navFiles),
                ),
              // Not for a phone being helped or a browser sharing its
              // screen, where a note would never arrive, nor a help
              // session's computer, where it would go with the session (the
              // web's too).
              if (!temporary &&
                  about['notes'] != false &&
                  about['id'] != 'android')
                OutlinedButton.icon(
                  onPressed: () => unawaited(_leaveNote()),
                  icon: const Icon(PsIcons.notePencil, size: 18),
                  label: Text(l.noteLeave),
                ),
              if (manage && !temporary)
                OutlinedButton.icon(
                  onPressed: () => unawaited(_share()),
                  icon: const Icon(PsIcons.shareNetwork, size: 18),
                  label: Text(l.commonShare),
                ),
            ],
          ),
        ),
      ),
      // The notes left here, and how each is doing (only once there's one;
      // never on a help session's computer).
      if (!temporary)
        KeyedSubtree(
          key: const ValueKey<String>('about:notes'),
          child: NotesLeft(
            server: _server,
            id: widget.id,
            host: d['name'] as String,
            bump: _notesBump,
            onAgent: (a) => _notesAgent = a,
          ),
        ),
      // What it is, in titled groups, two columns where there's room, as
      // the web's page (about_facts.dart and web/src/lib/facts.js).
      SettingsGroup(
        key: const ValueKey<String>('about:facts'),
        title: l.computerAbout,
        children: <Widget>[
          AboutSheet(
            sections: aboutSections(d, l),
            onPing: () => unawaited(
              showPing(
                context,
                AppScope.of(context).server!,
                widget.id,
                d['name'] as String,
              ),
            ),
            onProbe: (address) => unawaited(
              showProbe(
                context,
                AppScope.of(context).server!,
                widget.id,
                d['name'] as String,
                address,
                () => AppScope.of(context).hosts.hosts,
              ),
            ),
          ),
          // No hardware reported yet (an older agent, or never online):
          // said, as the web's page says it.
          if ((machine?['cpu'] == null) && (machine?['memory'] == null))
            Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s4, 0, Tk.s4, Tk.s3),
              child: Text(
                l.deviceHardwareLater,
                style: t.bodySmall?.copyWith(color: colors.textSecondary),
              ),
            ),
        ],
      ),
      // How it's reached and kept: one list.
      if (!temporary)
        SettingsGroup(
          title: l.navSettings,
          children: <Widget>[
            SettingsLink(
              icon: PsIcons.squaresFour,
              title: l.deviceGroup,
              value: d['group'] as String? ?? '',
              onTap: manage ? () => unawaited(_regroup()) : null,
            ),
            SettingsRow(
              icon: PsIcons.tag,
              title: l.deviceTags,
              subtitle: tags.isEmpty ? l.deviceTagsNone : null,
              below: Wrap(
                spacing: Tk.s2,
                runSpacing: Tk.s1,
                children: <Widget>[
                  for (final t in tags)
                    InputChip(
                      deleteIcon: const Icon(PsIcons.minusCircle, size: 14),
                      label: Text(t),
                      onDeleted: manage ? () => unawaited(_dropTag(t)) : null,
                    ),
                  // Typed in place and added with Enter, as the web's
                  // page (faster than a dialog for each).
                  if (manage)
                    _TagAdd(
                      hint: tags.isEmpty
                          ? l.deviceTagAddPlaceholder
                          : l.manageAdd,
                      label: l.deviceTagAdd,
                      enabled: !_busy,
                      onAdd: (tag) => tags.contains(tag)
                          ? Future<void>.value()
                          : _patch({
                              'tags': <String>[...tags, tag],
                            }),
                    ),
                ],
              ),
            ),
            SettingsRow(
              icon: PsIcons.doorOpen,
              title: l.deviceConnecting,
              subtitle: d['access'] == 'ask'
                  ? l.deviceAccessAskBody
                  : l.deviceAccessNowBody,
              below: PsSelect<String>(
                inline: true,
                label: l.deviceConnecting,
                value: d['access'] as String? ?? 'unattended',
                options: <(String, String)>[
                  ('unattended', l.deviceAccessNow),
                  ('ask', l.deviceAccessAsk),
                ],
                onChanged: manage
                    ? (v) => unawaited(_patch({'access': v}))
                    : null,
              ),
            ),
            if (manage)
              SettingsRow(
                icon: PsIcons.bellRinging,
                title: l.deviceWatch,
                // On (for an admin, everyone's), or off: the web's words.
                subtitle: d['watch'] == true
                    ? (admin ? l.deviceWatchBodyAdmin : l.deviceWatchBody)
                    : l.deviceWatchOff,
                trailing: Switch(
                  value: d['watch'] == true,
                  onChanged: (v) => unawaited(_patch({'watch': v})),
                ),
              ),
            if (manage && about['connection_notices'] is bool)
              SettingsRow(
                icon: PsIcons.bell,
                title: l.deviceConnectionNotices,
                subtitle: !online
                    ? l.deviceConnectionNoticesOffline
                    : about['connection_notices'] == true
                    ? l.deviceConnectionNoticesOn
                    : l.deviceConnectionNoticesOff,
                trailing: Switch(
                  value: about['connection_notices'] == true,
                  onChanged: online && !_busy
                      ? (v) => unawaited(_connectionNotices(v))
                      : null,
                ),
              ),
            if (manage && about['lock_on_disconnect'] is bool)
              SettingsRow(
                icon: PsIcons.lockKey,
                title: l.sessionLockOnLeave,
                subtitle: online
                    ? l.computerLockOnLeaveBody
                    : l.deviceConnectionNoticesOffline,
                trailing: Switch(
                  value: about['lock_on_disconnect'] == true,
                  onChanged: online && !_busy
                      ? (v) => unawaited(_lockOnLeave(v))
                      : null,
                ),
              ),
            if (manage && wakeable)
              Padding(
                padding: const EdgeInsets.all(Tk.s4),
                child: WakeViaPicker(
                  // Rebuilt with what the server holds after each change,
                  // and when the hosts here change.
                  key: ValueKey<String>(
                    '$wakeVia|${viaHosts.map((h) => h.id).join(',')}',
                  ),
                  value: wakeVia,
                  hosts: viaHosts,
                  none: l.deviceWakeThroughAutomatic,
                  helper: l.deviceWakeThroughHint,
                  stale: l.deviceWakeThroughGone,
                  onChanged: _busy ? null : (v) => unawaited(_setWakeVia(v)),
                ),
              ),
            if (manage) ...<Widget>[
              SettingsRow(
                icon: PsIcons.chartLine,
                title: l.deviceDiag,
                subtitle: switch (diagnostics) {
                  'keep' =>
                    windows ? l.deviceDiagKept : l.deviceDiagKeptJournal,
                  'hour' => l.deviceDiagUntil(
                    whenText(context, (d['diagnostics_until'] as num).toInt()),
                  ),
                  _ => l.deviceDiagBody,
                },
                below: PillChoice<String>(
                  options: <PillOption<String>>[
                    PillOption<String>('off', l.deviceDiagOff),
                    PillOption<String>('hour', l.deviceDiagOn),
                    PillOption<String>('keep', l.deviceDiagKeep),
                  ],
                  value: diagnostics,
                  onChanged: _busy
                      ? null
                      : (v) => unawaited(_diagnostics(v)),
                ),
              ),
              // Logs, with Get Logs, as the web's page has it.
              SettingsRow(
                icon: PsIcons.scroll,
                title: l.deviceLogsLabel,
                subtitle: online ? l.deviceLogBody : l.deviceLogOffline,
                trailing: OutlinedButton.icon(
                  onPressed: online && !_busy ? () => unawaited(_log()) : null,
                  icon: const Icon(PsIcons.scroll, size: 16),
                  label: Text(l.deviceLog),
                ),
              ),
            ],
            // Only where there's something to read or a way to write it,
            // as the web's page.
            // A wide window: the field itself, with Save once it's changed,
            // as the web's page; a phone: a row that opens it.
            if (manage && MediaQuery.sizeOf(context).width >= 1000)
              Padding(
                padding: const EdgeInsets.all(Tk.s4),
                child: LabeledField(
                  label: l.deviceNotes,
                  child: _NotesField(
                    key: ValueKey<String>('notes|${d['notes'] ?? ''}'),
                    initial: d['notes'] as String? ?? '',
                    hint: l.deviceNotesNone,
                    busy: _busy,
                    onSave: (v) => _patch({'notes': v}),
                  ),
                ),
              )
            else if (manage || (d['notes'] as String?)?.isNotEmpty == true)
              SettingsLink(
                icon: PsIcons.note,
                title: l.deviceNotes,
                subtitle: (d['notes'] as String?)?.isNotEmpty == true
                    ? d['notes'] as String
                    : l.deviceNotesNone,
                onTap: manage ? () => unawaited(_notes()) : null,
              ),
          ],
        ),
      if (manage && !temporary)
        _ShareLinks(server: _server, id: widget.id, name: '${d['name']}'),
      // A help session's too, as the web shows it (what runs there).
      SettingsGroup(
        key: const ValueKey<String>('about:agent'),
        title: l.deviceAgent,
        children: <Widget>[
          if (d['agent_version'] != null)
            SettingsRow(
              icon: PsIcons.hash,
              title: l.deviceAgentVersion,
              subtitle: '${d['agent_version']}',
            ),
          // Service or this person (the web console's Runs As).
          // As the web console's: version, build (and an update under
          // way), how it runs, then Restart and Reconnect. No build row
          // before the server knows how its agent stands (the web's too).
          if (d['agent'] != null)
            SettingsRow(
              icon: d['agent'] == 'behind'
                  ? PsIcons.arrowCircleUp
                  : PsIcons.checkCircle,
              iconColor: d['agent'] == 'behind' ? colors.accent : null,
              title: l.deviceAgentBuild,
              subtitle: _agentLabel(l, d['agent'] as String?),
              // As the web's button: Try Again after a failure, Updating…
              // (after the session) while it runs, else Update Agent.
              trailing: d['agent'] == 'behind' && admin && online
                  ? FilledButton.tonal(
                      onPressed: _busy || (updating && !updateFailed)
                          ? null
                          : () => unawaited(_update()),
                      child: Text(
                        updateFailed
                            ? l.commonTryAgain
                            : updating
                            ? (d['viewer'] != null
                                  ? l.computersUpdatingAfterSession
                                  : l.computersUpdating)
                            : l.deviceUpdateAgent,
                      ),
                    )
                  : null,
            ),
          if (d['update'] is Map && d['agent'] == 'behind')
            _updateRow(l, (d['update'] as Map).cast<String, Object?>()),
          if (d['runs_as'] == 'service' || d['runs_as'] == 'person')
            SettingsRow(
              icon: d['runs_as'] == 'service'
                  ? PsIcons.shieldStar
                  : PsIcons.person,
              iconColor: d['runs_as'] == 'person' ? colors.accent : null,
              title: l.deviceRunsAs,
              subtitle: d['runs_as'] == 'service'
                  ? l.deviceRunsAsService
                  : l.deviceRunsAsPerson,
              trailing:
                  d['runs_as'] == 'person' &&
                      about['id'] == 'windows' &&
                      admin &&
                      online
                  ? FilledButton.tonal(
                      onPressed: _busy || _upgradeUnderWay(d)
                          ? null
                          : () => unawaited(_upgrade()),
                      child: Text(
                        _upgradeUnderWay(d)
                            ? l.deviceUpgradeWaiting
                            : (d['upgrade'] as Map?)?['state'] == 'failed'
                            ? l.commonTryAgain
                            : l.deviceUpgrade,
                      ),
                    )
                  : null,
            ),
          if (d['runs_as'] == 'person' &&
              about['id'] != null &&
              about['id'] != 'windows')
            SettingsRow(
              icon: PsIcons.terminal,
              title: l.deviceUpgradeLinux,
              subtitle: 'periscope-agent install-service',
            ),
          if (d['runs_as'] == 'person' && _upgradeUnderWay(d))
            SettingsRow(
              icon: PsIcons.hourglass,
              title: l.deviceUpgradeApproval('${d['name']}'),
            ),
          if (d['runs_as'] == 'person' &&
              (d['upgrade'] as Map?)?['state'] == 'failed')
            SettingsRow(
              icon: PsIcons.warningCircle,
              iconColor: colors.unreachable,
              title: '${(d['upgrade'] as Map)['detail'] ?? ''}'.isEmpty
                  ? l.deviceUpgradeFailedPlain
                  : l.deviceUpgradeFailed('${(d['upgrade'] as Map)['detail']}'),
            ),
          // Power, as its card's menu has it: for whoever manages it,
          // never a help session's.
          if (manage && d['temporary'] != true)
            SettingsRow(
              icon: PsIcons.plugCharging,
              title: l.powerMenu,
              subtitle: l.devicePowerBody,
              trailing: FilledButton.tonal(
                onPressed: _busy ? null : () => unawaited(_power()),
                child: Text(l.powerMenu),
              ),
            ),
          // Run Command, after Power, as the web's row: the server's word on
          // whether it's offered here, and whether its agent can.
          if (runMay(d['commands']) case final may when may != RunMay.hidden)
            SettingsRow(
              icon: PsIcons.codeBlock,
              iconColor: may == RunMay.run ? null : colors.accent,
              title: l.runCommand,
              subtitle: switch (may) {
                RunMay.run => l.runCommandBody('${d['name']}'),
                RunMay.off => l.runCommandOffThere('${d['name']}'),
                _ => l.runCommandUpdate('${d['name']}'),
              },
              trailing: FilledButton.tonal(
                onPressed: may == RunMay.run
                    ? () => unawaited(_runCommand())
                    : null,
                child: Text(l.runCommand),
              ),
            ),
          if (about['id'] == 'windows') ...<Widget>[
            _controllerSupportRow(l, d, about, admin && online),
            if (d['controller_support'] is Map)
              _controllerSupportStatusRow(
                l,
                (d['controller_support'] as Map).cast<String, Object?>(),
                d['name'] as String? ?? '',
              ),
            _displaySupportRow(l, d, about, admin && online),
            if (d['display_support'] is Map)
              _controllerSupportStatusRow(
                l,
                (d['display_support'] as Map).cast<String, Object?>(),
                d['name'] as String? ?? '',
                display: true,
              ),
          ],
          SettingsRow(
            icon: PsIcons.puzzlePiece,
            title: l.deviceFeatures,
            below: Wrap(
              spacing: Tk.s2,
              runSpacing: Tk.s1,
              children: <Widget>[
                for (final (key, label) in <(String, String)>[
                  ('files', l.deviceCanFiles),
                  ('gamepads', l.deviceCanGamepads),
                  ('virtual_display', l.deviceCanVirtualDisplay),
                ])
                  Chip(
                    avatar: Icon(
                      about[key] == true ? PsIcons.check : PsIcons.prohibit,
                      size: 16,
                    ),
                    label: Text(label),
                  ),
              ],
            ),
          ),
        ],
      ),
      if (!temporary)
        SettingsGroup(
          title: l.deviceAccess,
          children: <Widget>[
            SettingsRow(
              icon: PsIcons.crown,
              title: l.deviceOwner,
              subtitle: d['owner'] as String? ?? '',
            ),
            SettingsLink(
              icon: PsIcons.shareNetwork,
              title: l.deviceSharedWith,
              subtitle: shared.isEmpty ? l.deviceNobody : shared.join(', '),
              onTap: manage ? () => unawaited(_share()) : null,
            ),
          ],
        ),
      // The latest runs here, each to look at again (the web's the same).
      if (manage && recent.isNotEmpty)
        SettingsGroup(
          title: l.runRecent,
          children: <Widget>[
            for (final r in recent)
              SettingsLink(
                icon: PsIcons.codeBlock,
                title: '${r['command']}',
                titleFamily: monoFont,
                subtitle: l.runCommandByWhen(
                  '${r['by']}',
                  whenText(context, (r['created'] as num?)?.toInt()),
                ),
                badge: Padding(
                  padding: const EdgeInsets.only(right: Tk.s2),
                  child: Text(
                    runStateWord(l, '${r['state']}', r['exit']),
                    style: TypeRoles.meta.style(
                      switch (runTone('${r['state']}')) {
                        RunTone.ok => colors.reachable,
                        RunTone.bad => colors.danger,
                        RunTone.busy => colors.accent,
                        RunTone.off => colors.textSecondary,
                      },
                    ),
                  ),
                ),
                onTap: () =>
                    unawaited(_runCommand(run: (r['id']! as num).toInt())),
              ),
          ],
        ),
      if (manage)
        SettingsGroup(
          title: l.deviceHistory,
          // Its sessions recorded on the server (Record Sessions), for
          // whoever sees its History, as the web's computer page.
          action: OutlinedButton.icon(
            onPressed: () => unawaited(
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => RecordingsScreen(
                    device: widget.id,
                    backLabel: d['name'] as String? ?? '',
                  ),
                ),
              ),
            ),
            icon: const Icon(PsIcons.videoCamera, size: 18),
            label: Text(l.recordingsTitle),
          ),
          children: <Widget>[
            if (history.isEmpty)
              SettingsRow(
                icon: PsIcons.clockCounterClockwise,
                title: l.deviceHistoryEmpty,
              )
            else
              for (final e in (_allHistory ? history : history.take(8)))
                _historyRow(context, l, (e as Map).cast<String, Object?>(), d),
            if (history.length > 8 && !_allHistory)
              SettingsLink(
                icon: PsIcons.caretDoubleDown,
                title: l.deviceShowAll(history.length),
                onTap: () => setState(() => _allHistory = true),
              ),
            // All of it as a file, kept to this computer (for a member who
            // owns it, what its History shows).
            SettingsLink(
              icon: PsIcons.trayArrowUp,
              title: l.activityExportTitle,
              onTap: () => unawaited(
                showExportActivity(
                  context,
                  filter: ExportFilter(device: widget.id),
                  computer: d['name'] as String? ?? '',
                ),
              ),
            ),
          ],
        ),
      // Apart, at the end, alone: nothing everyday sits beside it.
      if (manage)
        SettingsGroup(
          title: temporary ? l.computerEndHelpTitle : l.computerRemoveTitle,
          children: <Widget>[
            SettingsRow(
              icon: temporary ? PsIcons.phoneDisconnect : PsIcons.minusCircle,
              iconColor: colors.danger,
              title: temporary ? l.computerEndHelpBody : l.deviceRemoveBody,
              trailing: FilledButton(
                style: dangerButtonStyle(context),
                onPressed: () => unawaited(temporary ? _endHelp() : _remove()),
                child: Text(temporary ? l.hostEndHelpSession : l.manageRemove),
              ),
            ),
          ],
        ),
    ];
  }

  /// Where an update it was told to make has got to (agent_update.dart, as
  /// the web's page words it).
  Widget _updateRow(AppLocalizations l, Map<String, Object?> u) {
    final status = updateStatus(l, u);
    if (status == null) return const SizedBox.shrink();
    final failed = status.failed;
    return SettingsRow(
      icon: failed ? PsIcons.warningCircle : PsIcons.arrowCircleUp,
      iconColor: failed ? Theme.of(context).colorScheme.error : null,
      title: l.deviceUpdateTitle,
      subtitle: failed && status.detail.isNotEmpty
          ? '${status.text}: ${status.detail}'
          : status.text,
      below: status.percent != null
          ? LinearProgressIndicator(value: status.percent! / 100)
          : null,
    );
  }

  /// Its controller support driver, with Install or Update when it offers one.
  Widget _controllerSupportRow(
    AppLocalizations l,
    Map<String, Object?> d,
    Map<String, Object?> about,
    bool canAsk,
  ) {
    final version = about['gamepad_driver'] as String?;
    final action = about['gamepad_driver_action'] as String?;
    final c = d['controller_support'];
    final state = c is Map ? c['state'] : null;
    final running = state != null && state != 'done' && state != 'failed';
    return SettingsRow(
      icon: PsIcons.gameController,
      title: l.deviceControllerSupport,
      subtitle: version != null
          ? l.deviceControllerSupportVersion(version)
          : about['gamepads'] == true
          ? l.deviceControllerSupportInstalled
          : l.deviceControllerSupportNone,
      trailing: action != null && canAsk
          ? FilledButton.tonal(
              onPressed: _busy || running
                  ? null
                  : () => unawaited(_controllerSupport()),
              child: Text(
                state == 'failed'
                    ? l.manageTryAgain
                    : action == 'update'
                    ? l.deviceControllerSupportUpdate
                    : l.deviceControllerSupportInstall,
              ),
            )
          : null,
    );
  }

  /// Its virtual display driver, with Install or Update when it offers one
  /// (only the service can; a person's agent needs Full Access first).
  Widget _displaySupportRow(
    AppLocalizations l,
    Map<String, Object?> d,
    Map<String, Object?> about,
    bool canAsk,
  ) {
    final version = about['display_driver'] as String?;
    final action = about['display_driver_action'] as String?;
    final c = d['display_support'];
    final state = c is Map ? c['state'] : null;
    final running = state != null && state != 'done' && state != 'failed';
    return SettingsRow(
      icon: PsIcons.rectangleDashed,
      title: l.deviceVirtualDisplay,
      subtitle: version != null
          ? l.deviceVirtualDisplayVersion(version)
          : d['runs_as'] == 'person'
          ? l.deviceVirtualDisplayNeedsFullAccess
          : l.deviceVirtualDisplayNone,
      trailing: action != null && canAsk
          ? FilledButton.tonal(
              onPressed: _busy || running
                  ? null
                  : () => unawaited(_displaySupport()),
              child: Text(
                state == 'failed'
                    ? l.manageTryAgain
                    : action == 'update'
                    ? l.deviceVirtualDisplayUpdate
                    : l.deviceVirtualDisplayInstall,
              ),
            )
          : null,
    );
  }

  /// Where installing a driver has got to: controller support, or the
  /// virtual display's ([display]).
  Widget _controllerSupportStatusRow(
    AppLocalizations l,
    Map<String, Object?> c,
    String pc, {
    bool display = false,
  }) {
    final failed = c['state'] == 'failed';
    final detail = '${c['detail'] ?? ''}';
    final text = switch (c['state']) {
      'sent' => l.csSent,
      'downloading' => l.csDownloading,
      'approval' => l.csApproval(pc),
      'installing' => l.csInstalling,
      'done' => display ? l.vdDone : l.csDone,
      'failed' => display ? l.vdFailed : l.csFailed,
      _ => '',
    };
    final running = c['state'] != 'done' && !failed;
    return SettingsRow(
      icon: failed
          ? PsIcons.warningCircle
          : running
          ? PsIcons.downloadSimple
          : PsIcons.checkCircle,
      iconColor: failed ? Theme.of(context).colorScheme.error : null,
      title: text,
      subtitle: detail.isEmpty ? null : detail,
      below: running ? const PsLoadingBar() : null,
    );
  }

  Widget _historyRow(
    BuildContext context,
    AppLocalizations l,
    Map<String, Object?> e,
    Map<String, Object?> d,
  ) {
    final line = describeEvent(l, <String, Object?>{
      ...e,
      'actor': e['who'],
    }, device: d['name'] as String?);
    return SettingsRow(
      icon: line.icon,
      iconColor: line.warn ? Theme.of(context).colorScheme.error : null,
      title: line.text,
      subtitle: whenText(context, (e['at'] as num?)?.toInt()),
    );
  }
}

/// Share computer [id] from anywhere (its card's menu as on its page): who
/// may reach it, and what each may do. Resolves to whether it was saved.
Future<bool> showShareComputer(
  BuildContext context,
  PeriscopeServer server,
  int id,
) async {
  Map<String, Object?>? device;
  if (!await attempt(context, () async {
    device = ((await server.api('GET', '/devices/$id')) as Map)
        .cast<String, Object?>();
  })) {
    return false;
  }
  if (!context.mounted || device == null) return false;
  return await showPsDialog<bool>(
        context: context,
        builder: (_) => _ShareDialog(server, device!),
      ) ==
      true;
}

/// Removes computer [id] from the server after asking, one computer's way
/// (its page, and its card's menu, as the web console's Remove): its name in
/// the question, and its agent uninstalled too unless that's unticked (what's
/// usually meant by removing a computer). True when it's gone.
Future<bool> removeComputer(
  BuildContext context,
  PeriscopeServer server,
  int id,
  String name, {
  required bool online,
}) async {
  final l = context.l10n;
  final uninstall = ValueNotifier<bool>(true);
  final go = await showPsDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: DialogTitle(l.deviceRemoveTitle(name)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(l.deviceRemoveBody),
          ValueListenableBuilder<bool>(
            valueListenable: uninstall,
            builder: (_, on, _) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: on,
              onChanged: (v) => uninstall.value = v ?? false,
              title: Text(l.deviceRemoveUninstall),
              subtitle: Text(
                online
                    ? l.deviceRemoveUninstallOnline
                    : l.deviceRemoveUninstallOffline,
              ),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          style: dangerButtonStyle(ctx),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l.manageRemove),
        ),
      ],
    ),
  );
  final wantUninstall = uninstall.value;
  uninstall.dispose();
  if (go != true || !context.mounted) return false;
  return attempt(
    context,
    () => server.api(
      'DELETE',
      '/devices/$id',
      query: <String, String>{'uninstall': '$wantUninstall'},
    ),
  );
}

/// Tells computer [id]'s agent to update, when nobody's connected; its card
/// and page say "Updating…" until the agent says how it's going.
Future<void> updateComputerAgent(
  BuildContext context,
  PeriscopeServer server,
  int id,
) async {
  server.markUpdating(id);
  final ok = await attempt(
    context,
    () => server.api(
      'POST',
      '/deploy/update',
      body: <String, Object>{
        'devices': <int>[id],
      },
    ),
    done: context.l10n.deviceUpdateSent,
  );
  if (!ok) server.markUpdating(id, on: false);
}

/// Who a computer is shared with, and what each may do with it.
class _ShareDialog extends StatefulWidget {
  const _ShareDialog(this.server, this.device);
  final PeriscopeServer server;
  final Map<String, Object?> device;

  @override
  State<_ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends State<_ShareDialog> {
  List<Map<String, Object?>>? _people;
  final Map<int, int> _rights = <int, int>{};
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final id = widget.device['id'];
      final directory =
          await widget.server.api('GET', '/people/directory') as Map;
      final shares =
          await widget.server.api('GET', '/devices/$id/shares') as Map;
      final owner = (widget.device['owner_id'] as num?)?.toInt();
      final rights = (shares['rights'] as Map? ?? const {})
          .cast<String, Object?>();
      if (!mounted) return;
      setState(() {
        _people = <Map<String, Object?>>[
          for (final p in directory['people'] as List)
            if ((p as Map)['id'] != owner) p.cast<String, Object?>(),
        ];
        for (final who in (shares['people'] as List).cast<num>()) {
          _rights[who.toInt()] = (rights['$who'] as num?)?.toInt() ?? 7;
        }
      });
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.server.api(
        'PUT',
        '/devices/${widget.device['id']}/shares',
        body: <String, Object>{
          'people': _rights.keys.toList(),
          'rights': <String, int>{
            for (final e in _rights.entries) '${e.key}': e.value,
          },
        },
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final people = _people;
    return AlertDialog(
      title: DialogTitle(l.shareTitle(widget.device['name'] as String)),
      content: DialogWidth(
        child: people == null
            ? Padding(
                padding: const EdgeInsets.all(Tk.s5),
                child: _error == null
                    ? const Center(child: PsSpinner())
                    : Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.device['access'] == 'ask'
                          ? '${l.shareBody} ${l.shareBodyAsk}'
                          : l.shareBody,
                    ),
                    const SizedBox(height: Tk.s3),
                    SharePeopleList(
                      people: people,
                      chosen: _rights,
                      onPick: (id, on) => setState(
                        () => on ? _rights[id] = 7 : _rights.remove(id),
                      ),
                      onRights: (id, bits) =>
                          setState(() => _rights[id] = bits),
                      enabled: !_busy,
                    ),
                    if (_error != null)
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: people == null || _busy ? null : () => unawaited(_save()),
          child: Text(l.manageSave),
        ),
      ],
    );
  }
}

/// A computer's share links: made, listed and turned off.
class _ShareLinks extends StatefulWidget {
  const _ShareLinks({
    required this.server,
    required this.id,
    required this.name,
  });
  final PeriscopeServer server;
  final int id;
  final String name;

  @override
  State<_ShareLinks> createState() => _ShareLinksState();
}

class _ShareLinksState extends State<_ShareLinks> {
  List<Map<String, Object?>> _links = const <Map<String, Object?>>[];
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final r = await widget.server.api(
        'GET',
        '/devices/${widget.id}/share-links',
      ) as Map;
      if (mounted) {
        setState(() {
          _error = null;
          _links = <Map<String, Object?>>[
            for (final x in (r['links'] as List? ?? const <Object?>[]))
              (x as Map).cast<String, Object?>(),
          ];
        });
      }
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = context.l10n.commonSomethingWrong);
    }
  }

  Future<void> _make() async {
    final choice = await showPsDialog<_LinkChoice>(
      context: context,
      builder: (_) => const _LinkDialog(),
    );
    if (choice == null || !mounted) return;
    try {
      final r = await widget.server.api(
        'POST',
        '/devices/${widget.id}/share-links',
        body: <String, Object?>{
          'minutes': choice.minutes,
          'uses': choice.uses,
          'ask': choice.ask,
        },
      ) as Map;
      if (!mounted) return;
      final url = '${r['url']}';
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .toast(context.l10n.shareLinkCopied);
      await _load();
    } on ServerException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .toast(e.message, error: true);
      }
    }
  }

  Future<void> _off(String token) async {
    try {
      await widget.server.api('DELETE', '/share-links/$token');
      if (mounted) {
        ScaffoldMessenger.of(context).toast(context.l10n.shareLinkTurnedOff);
      }
      await _load();
    } on ServerException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .toast(e.message, error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return SettingsGroup(
      title: l.shareLinkTitle,
      footer: l.shareLinkBody(widget.name),
      children: <Widget>[
        SettingsLink(
          icon: PsIcons.link,
          title: l.shareLinkMake,
          subtitle: l.shareLinkMakeBody,
          onTap: () => unawaited(_make()),
        ),
        if (_error != null)
          SettingsRow(
            icon: PsIcons.cloudSlash,
            title: l.manageLoadFailed(_error!),
            trailing: TextButton(
              onPressed: () => unawaited(_load()),
              child: Text(l.manageTryAgain),
            ),
          ),
        for (final x in _links)
          SettingsRow(
            icon: PsIcons.clockCountdown,
            // "Until 7:44 PM", "3 opens left, made by Jay": the web
            // console's words, commas between.
            title: _capitalized(
              untilText(context, ((x['expires'] as num?) ?? 0).toInt()),
            ),
            subtitle: <String>[
              if (x['in_use'] == true) l.shareLinkInUse,
              if (x['uses_left'] == 0)
                l.shareLinkNoUsesLeft
              else if (x['uses_left'] != null)
                l.shareLinkUsesLeft('${x['uses_left']}'),
              if (x['ask'] == false) l.shareLinkNoAsk,
              l.shareLinkMadeBy('${x['by']}'),
            ].join(', '),
            // A change of state, so a button (outlined), not a link.
            trailing: OutlinedButton(
              onPressed: () => unawaited(_off('${x['token']}')),
              child: Text(l.shareLinkOff),
            ),
          ),
      ],
    );
  }
}

String _capitalized(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

class _LinkChoice {
  const _LinkChoice(this.minutes, this.uses, this.ask);
  final int minutes;

  /// How many times it may open; any number when null.
  final int? uses;
  final bool ask;
}

class _LinkDialog extends StatefulWidget {
  const _LinkDialog();

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  int _minutes = 60;
  bool _ask = true;
  final TextEditingController _uses = TextEditingController();

  @override
  void dispose() {
    _uses.dispose();
    super.dispose();
  }

  /// The opens asked for: 1 to 1000, or none (any number).
  int? get _usesValue {
    return int.tryParse(_uses.text.trim())?.clamp(1, 1000);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final options = <int, String>{
      15: l.shareFor15,
      60: l.shareFor1h,
      480: l.shareFor8h,
      1440: l.shareFor1d,
      10080: l.shareFor7d,
    };
    return AlertDialog(
      title: DialogTitle(l.shareLinkMake),
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l.shareLinkDialogBody),
            const SizedBox(height: Tk.s4),
            LabeledField(label: l.shareLinkWorksFor, child: PsSelect<int>(
              value: _minutes,
              decoration: InputDecoration(),
              options: <(int, String)>[
                for (final e in options.entries) (e.key, e.value),
              ],
              onChanged: (v) => setState(() => _minutes = v),
            )),
            const SizedBox(height: Tk.s3),
            // As the web console's: how many times it may open, or any.
            LabeledField(label: l.shareLinkOpens, child: TextField(
              controller: _uses,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              decoration: InputDecoration(
                hintText: l.shareLinkAnyNumber,
              ),
            )),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.shareLinkAsk),
              subtitle: Text(l.shareLinkAskBody),
              value: _ask,
              onChanged: (v) => setState(() => _ask = v),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context)
                  .pop(_LinkChoice(_minutes, _usesValue, _ask)),
          child: Text(l.shareLinkMakeCopy),
        ),
      ],
    );
  }
}

/// About This Computer: each group's title, then its facts as [FactSheet]
/// lays them out, a word beside a label where there is one ([AboutFact.tag]),
/// several lines where a network has them, and a bar that turns brass when
/// it's nearly full (the web's page draws the same).
class AboutSheet extends StatelessWidget {
  const AboutSheet({
    required this.sections,
    this.onPing,
    this.onProbe,
    super.key,
  });

  final List<AboutSection> sections;

  /// Ping, beside the response time.
  final VoidCallback? onPing;

  /// Check From the Network, for an offline computer's address.
  final ValueChanged<String>? onProbe;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final s in sections) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s4, Tk.s4, Tk.s1),
            child: Text(
              s.title,
              style: t.labelLarge?.copyWith(
                color: c.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          FactSheet.of(s.facts, onPing: onPing, onProbe: onProbe),
        ],
      ],
    );
  }
}

/// Facts about a computer, as the web's page has them: a label and its
/// value on each line, two columns where there's room, no icon per line. A
/// line with a share (0 to 1) shows how full it is under its value, in brass
/// once it's nearly full.
class FactSheet extends StatelessWidget {
  FactSheet({required List<(String, String, double?)> facts, super.key})
    : facts = <AboutFact>[
        for (final f in facts) AboutFact(f.$1, f.$2, share: f.$3),
      ],
      onPing = null,
      onProbe = null;

  const FactSheet.of(this.facts, {this.onPing, this.onProbe, super.key});

  final List<AboutFact> facts;
  final VoidCallback? onPing;
  final ValueChanged<String>? onProbe;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    Widget line(AboutFact f) => Container(
      padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 128,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Tooltip(
                  message: f.path ?? '',
                  child: Text(
                    f.label,
                    style: t.bodyMedium?.copyWith(color: c.textSecondary),
                  ),
                ),
                if (f.tag case final tag?)
                  Text(tag, style: t.bodySmall?.copyWith(color: c.textFaint)),
              ],
            ),
          ),
          const SizedBox(width: Tk.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (final text in f.lines ?? <String>[f.value])
                  SelectableText(
                    text,
                    style: f.mono
                        ? monoStyle(
                            context,
                            size: text.startsWith('MAC ') ? 12 : 13,
                            color: text.startsWith('MAC ') ? c.textFaint : null,
                          )
                        : t.bodyMedium,
                  ),
                if ((f.probe, onProbe) case (final address?, final probe?))
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: Tk.s2),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => probe(address),
                    icon: const Icon(PsIcons.speedometer, size: 16),
                    label: Text(context.l10n.probeAction),
                  ),
                if (f.ping && onPing != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: Tk.s2),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onPing,
                    icon: const Icon(PsIcons.speedometer, size: 16),
                    label: Text(context.l10n.pingAction),
                  ),
                if (f.chart case final chart?) ...<Widget>[
                  const SizedBox(height: 4),
                  Tooltip(
                    message: context.l10n.deviceResponseHint,
                    child: ResponseChart(samples: chart),
                  ),
                ],
                if (f.share case final share?) ...<Widget>[
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: share.clamp(0, 1).toDouble(),
                        minHeight: 6,
                        backgroundColor: c.surfaceHigh,
                        color: share >= 0.9 ? c.accent : c.textFaint,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 640) {
          return Column(children: <Widget>[for (final f in facts) line(f)]);
        }
        final half = (facts.length / 2).ceil();
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                children: <Widget>[for (final f in facts.take(half)) line(f)],
              ),
            ),
            Expanded(
              child: Column(
                children: <Widget>[for (final f in facts.skip(half)) line(f)],
              ),
            ),
          ],
        );
      },
    );
  }
}


/// A tag typed in place and added with Enter, as the web console's page.
class _TagAdd extends StatefulWidget {
  const _TagAdd({
    required this.hint,
    required this.label,
    required this.onAdd,
    this.enabled = true,
  });

  final String hint;
  final String label;
  final Future<void> Function(String tag) onAdd;
  final bool enabled;

  @override
  State<_TagAdd> createState() => _TagAddState();
}

class _TagAddState extends State<_TagAdd> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit(String value) async {
    final tag = value.trim();
    if (tag.isEmpty) return;
    _text.clear();
    await widget.onAdd(tag);
    if (mounted) _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return SizedBox(
      width: 200,
      height: 32,
      child: TextField(
        controller: _text,
        focusNode: _focus,
        enabled: widget.enabled,
        maxLength: maxTagLength,
        textInputAction: TextInputAction.done,
        onSubmitted: (v) => unawaited(_submit(v)),
        style: TypeRoles.meta.style(c.textPrimary),
        decoration: InputDecoration(
          isDense: true,
          counterText: '',
          hintText: widget.hint,
          semanticCounterText: '',
          labelText: null,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          prefixIcon: Icon(PsIcons.plus, size: 14, color: c.textFaint),
          prefixIconConstraints: const BoxConstraints(minWidth: 28),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(Tk.radiusSm),
            borderSide: BorderSide(color: c.borderStrong),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(Tk.radiusSm),
            borderSide: BorderSide(color: c.accent),
          ),
        ),
      ),
    );
  }
}


/// A computer's notes in place, with Cancel and Save once they're changed,
/// as the web console's page has them on a wide window.
class _NotesField extends StatefulWidget {
  const _NotesField({
    required this.initial,
    required this.hint,
    required this.onSave,
    this.busy = false,
    super.key,
  });

  final String initial;
  final String hint;
  final Future<void> Function(String notes) onSave;
  final bool busy;

  @override
  State<_NotesField> createState() => _NotesFieldState();
}

class _NotesFieldState extends State<_NotesField> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _dirty => _text.text != widget.initial;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          controller: _text,
          minLines: 3,
          maxLines: 8,
          maxLength: 4000,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(hintText: widget.hint, counterText: ''),
        ),
        if (_dirty) ...<Widget>[
          const SizedBox(height: Tk.s2),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              TextButton(
                onPressed: () => setState(() => _text.text = widget.initial),
                child: Text(l.commonCancel),
              ),
              const SizedBox(width: Tk.s2),
              FilledButton(
                onPressed: widget.busy
                    ? null
                    : () => unawaited(widget.onSave(_text.text)),
                child: Text(l.manageSave),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
