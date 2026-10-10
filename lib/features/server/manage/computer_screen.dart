import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../hosts/model/host_os.dart';
import '../../../app/app_scope.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../../backup/host_mirror.dart';
import '../../files/downloads.dart' show formatBytes;
import '../../hosts/model/host.dart';
import '../../sessions/session_manager.dart';
import '../../wake/wake_dialog.dart';
import '../../wake/wake_job.dart';
import '../../wake/wake_via_picker.dart';
import '../periscope_server.dart';
import 'events.dart';
import 'agent_logs.dart';
import 'manage_common.dart';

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

  @override
  void initState() {
    super.initState();
    // While an update or a driver install is under way, follow it (the web
    // page does the same).
    _poll = Timer.periodic(const Duration(seconds: 1), (_) {
      // Not while the app is in the background (the web page waits too).
      final shown =
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (mounted && shown && _running(data)) unawaited(reload());
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  static bool _running(Map<String, Object?>? d) {
    if (d == null) return false;
    final u = d['update'];
    bool installing(Object? c) =>
        c is Map && c['state'] != 'done' && c['state'] != 'failed';
    return (u is Map && u['state'] != 'failed' && d['agent'] == 'behind') ||
        installing(d['controller_support']) ||
        installing(d['display_support']);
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

  Future<void> _addTag() async {
    final l = context.l10n;
    final tag = await askText(
      context,
      title: l.deviceTagAdd,
      label: l.deviceTagLabel,
      maxLength: 24,
    );
    if (tag == null) return;
    await _patch({
      'tags': <String>[..._tags, tag],
    });
  }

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
    );
    if (notes != null) await _patch({'notes': notes});
  }

  /// Wakes it as a saved host is woken: asked first if that's on, then the
  /// waking dialog until its agent is back online; closed early, the page
  /// watches on and says when it's up.
  Future<void> _wake() async {
    final name = data!['name'] as String;
    if (!await confirmWake(context, name, thenConnect: false)) return;
    if (!mounted) return;
    final outcome = await showWake(
      context,
      () => ServerWakeJob.of(
        context,
        widget.id,
        name,
        wakeVia: data!['wake_via'] as String?,
      ),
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
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      up
          ? SnackBar(
              content: Text(l.hostsAwake(name)),
              action: SnackBarAction(
                label: l.commonConnect,
                onPressed: () => unawaited(_connect()),
              ),
            )
          : SnackBar(
              duration: const Duration(seconds: 10),
              content: Text(l.hostsNotAwake(name)),
              action: SnackBarAction(
                label: l.hostsWakeAgain,
                onPressed: () => unawaited(_wake()),
              ),
            ),
    );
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
    final l = context.l10n;
    setState(() => _busy = true);
    await attempt(
      context,
      () => _server.api(
        'POST',
        '/deploy/update',
        body: <String, Object>{
          'devices': <int>[widget.id],
        },
      ),
      done: l.deviceUpdateSent,
    );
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
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ShareDialog(_server, data!),
    );
    if (saved == true) await reload();
  }

  Future<void> _remove() async {
    final l = context.l10n;
    final uninstall = ValueNotifier<bool>(false);
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.deviceRemoveTitle(data!['name'] as String)),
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
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l.manageRemove),
          ),
        ],
      ),
    );
    final wantUninstall = uninstall.value;
    uninstall.dispose();
    if (go != true || !mounted) return;
    if (await attempt(
      context,
      () => _server.api(
        'DELETE',
        '/devices/${widget.id}',
        query: <String, String>{'uninstall': '$wantUninstall'},
      ),
    )) {
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final d = data;
    return Scaffold(
      appBar: AppBar(title: Text(d?['name'] as String? ?? l.manageComputers)),
      body: d == null
          ? LoadState(error: loadError, onRetry: () => unawaited(reload()))
          : AdaptivePage(children: _groups(context, l, d)),
    );
  }

  String _agentLabel(AppLocalizations l, String? state) => switch (state) {
    'current' => l.agentCurrent,
    'behind' => l.agentBehind,
    'no-build' => l.agentNoBuild,
    _ => l.agentUnknown,
  };

  String _uptime(int boot) {
    final s = DateTime.now().millisecondsSinceEpoch ~/ 1000 - boot;
    final days = s ~/ 86400;
    final h = s % 86400 ~/ 3600;
    final min = s % 3600 ~/ 60;
    if (days > 0) return '$days d $h h';
    if (h > 0) return '$h h $min min';
    return '$min min';
  }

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

    String? aboutText(String key) {
      final v = about[key];
      return v is String && v.isNotEmpty ? v : null;
    }

    Widget fact(IconData icon, String title, String? value) => value == null
        ? const SizedBox.shrink()
        : SettingsRow(icon: icon, title: title, subtitle: value);

    final memory = (machine?['memory'] as num?)?.toInt();
    final memoryFree = (machine?['memory_free'] as num?)?.toInt();
    final battery = (machine?['battery'] as Map?)?.cast<String, Object?>();
    final disks = (machine?['disks'] as List? ?? const <Object?>[]);
    final addresses = (machine?['addresses'] as List? ?? const <Object?>[]);
    final boot = (machine?['boot'] as num?)?.toInt();
    final system = systemName(aboutText('name'), aboutText('version'));
    final history = (d['history'] as List? ?? const <Object?>[]);
    // Woken by a MAC it reported, so whoever may wake it picks how.
    final wakeable = addresses.any(
      (a) =>
          a is Map &&
          a['mac'] != null &&
          (a['kind'] == 'wired' || a['kind'] == 'wifi'),
    );
    final wakeVia = d['wake_via'] as String?;
    final viaHosts = manage && wakeable ? _wakeViaHosts() : const <Host>[];

    return <Widget>[
      SettingsGroup(
        title: l.deviceStatus,
        children: <Widget>[
          SettingsRow(
            icon: PsIcons.circleFill,
            iconColor: online ? colors.reachable : colors.textFaint,
            title: online
                ? (viewer != null ? l.computerInUse(viewer) : l.computerOnline)
                : l.computerOffline,
            subtitle: online
                ? null
                : l.computerLastSeen(
                    whenText(context, (d['last_seen'] as num?)?.toInt()),
                  ),
            trailing: !online && d['can_wake'] == true && manage
                ? FilledButton.tonal(
                    onPressed: _busy || _waking
                        ? null
                        : () => unawaited(_wake()),
                    child: Text(_waking ? l.statusWaking : l.deviceWake),
                  )
                : null,
          ),
        ],
      ),
      SettingsGroup(
        title: l.deviceDetails,
        children: <Widget>[
          SettingsLink(
            icon: PsIcons.identificationBadge,
            title: l.deviceName,
            value: d['name'] as String,
            onTap: manage ? () => unawaited(_rename()) : () {},
          ),
          if (!temporary) ...<Widget>[
            SettingsLink(
              icon: PsIcons.folder,
              title: l.deviceGroup,
              value: d['group'] as String? ?? '',
              onTap: manage ? () => unawaited(_regroup()) : () {},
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
                      deleteIcon: const Icon(PsIcons.x, size: 14),
                      label: Text(t),
                      onDeleted: manage ? () => unawaited(_dropTag(t)) : null,
                    ),
                  if (manage)
                    ActionChip(
                      avatar: const Icon(PsIcons.plus, size: 16),
                      label: Text(l.deviceTagAdd),
                      onPressed: () => unawaited(_addTag()),
                    ),
                ],
              ),
            ),
            if (manage)
              SettingsRow(
                icon: PsIcons.bellRinging,
                title: l.deviceWatch,
                subtitle: l.deviceWatchBody,
                trailing: Switch(
                  value: d['watch'] == true,
                  onChanged: (v) => unawaited(_patch({'watch': v})),
                ),
              ),
            SettingsRow(
              icon: PsIcons.lockOpen,
              title: l.deviceConnecting,
              below: SegmentedButton<String>(
                // The tick would take the room the longer label needs.
                showSelectedIcon: false,
                segments: <ButtonSegment<String>>[
                  ButtonSegment<String>(
                    value: 'unattended',
                    label: Text(l.deviceAccessNow),
                  ),
                  ButtonSegment<String>(
                    value: 'ask',
                    label: Text(l.deviceAccessAsk),
                  ),
                ],
                selected: <String>{d['access'] as String? ?? 'unattended'},
                onSelectionChanged: manage
                    ? (v) => unawaited(_patch({'access': v.first}))
                    : null,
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
            SettingsLink(
              icon: PsIcons.notepad,
              title: l.deviceNotes,
              subtitle: (d['notes'] as String?)?.isNotEmpty == true
                  ? d['notes'] as String
                  : (manage ? l.deviceNotesNone : null),
              onTap: manage ? () => unawaited(_notes()) : () {},
            ),
          ],
        ],
      ),
      if (about.isNotEmpty || machine != null)
        SettingsGroup(
          title: l.deviceSystem,
          children: <Widget>[
            fact(
              PsIcons.monitor,
              l.deviceSystem,
              system.isEmpty ? null : system,
            ),
            fact(PsIcons.cpu, l.deviceKernel, aboutText('kernel')),
            fact(PsIcons.monitor, l.deviceDesktop, aboutText('desktop')),
            fact(PsIcons.cpu, l.deviceGraphics, aboutText('gpu')),
            fact(PsIcons.filmStrip, l.devicePicture, aboutText('encoder')),
            fact(PsIcons.devices, l.deviceModel, machine?['model'] as String?),
            fact(
              PsIcons.gauge,
              l.deviceProcessor,
              machine?['cpu'] == null
                  ? null
                  : '${machine!['cpu']}'
                        '${machine['cores'] == null ? '' : ', ${l.deviceCores((machine['cores'] as num).toInt())}'}',
            ),
            fact(
              PsIcons.database,
              l.deviceMemory,
              memory == null
                  ? null
                  : memoryFree == null
                  ? formatBytes(memory)
                  : l.deviceMemoryUsed(
                      formatBytes(memoryFree),
                      formatBytes(memory),
                    ),
            ),
            for (final disk in disks)
              fact(
                PsIcons.disc,
                diskName(l, disk as Map),
                l.deviceMemoryUsed(
                  formatBytes((disk['free'] as num?)?.toInt() ?? 0),
                  formatBytes((disk['size'] as num?)?.toInt() ?? 0),
                ),
              ),
            if (battery != null)
              fact(
                PsIcons.batteryHigh,
                l.deviceBattery,
                battery['charging'] == true
                    ? l.deviceBatteryCharging('${battery['level']}')
                    : l.deviceBatteryLevel('${battery['level']}'),
              ),
            if (boot != null && online)
              fact(PsIcons.timer, l.deviceUptime, _uptime(boot)),
            fact(
              PsIcons.user,
              l.deviceSignedInUser,
              machine?['user'] as String?,
            ),
          ],
        ),
      if (addresses.isNotEmpty)
        SettingsGroup(
          title: l.deviceNetworks,
          children: <Widget>[
            for (final a in addresses)
              SettingsRow(
                icon: switch ((a as Map)['kind']) {
                  'wifi' => PsIcons.wifiHigh,
                  'vpn' => PsIcons.lockKey,
                  'virtual' => PsIcons.stack,
                  _ => PsIcons.network,
                },
                title: '${a['network']}',
                subtitle: <String>[
                  '${a['address']}',
                  if (a['mac'] != null) '${a['mac']}',
                ].join(' · '),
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
                  helper: l.deviceWakeThroughHelp,
                  stale: l.deviceWakeThroughGone,
                  onChanged: _busy ? null : (v) => unawaited(_setWakeVia(v)),
                ),
              ),
          ],
        ),
      if (manage && !temporary)
        _ShareLinks(server: _server, id: widget.id, name: '${d['name']}'),
      if (!temporary)
        SettingsGroup(
          title: l.deviceAgent,
          children: <Widget>[
            if (d['agent_version'] != null)
              SettingsRow(
                icon: PsIcons.hash,
                title: l.deviceAgentVersion,
                subtitle: '${d['agent_version']}',
              ),
            // Service or this person (the web console's Runs As).
            if (d['runs_as'] == 'service' || d['runs_as'] == 'person')
              SettingsRow(
                icon: d['runs_as'] == 'service'
                    ? PsIcons.shieldCheck
                    : PsIcons.user,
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
                icon: PsIcons.terminalWindow,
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
                    : l.deviceUpgradeFailed(
                        '${(d['upgrade'] as Map)['detail']}',
                      ),
              ),
            SettingsRow(
              icon: d['agent'] == 'behind'
                  ? PsIcons.arrowCircleUp
                  : PsIcons.checkCircle,
              iconColor: d['agent'] == 'behind' ? colors.accent : null,
              title: l.deviceAgentBuild,
              subtitle: _agentLabel(l, d['agent'] as String?),
              trailing: d['agent'] == 'behind' && admin && online
                  ? FilledButton.tonal(
                      onPressed: _busy ? null : () => unawaited(_update()),
                      child: Text(l.deviceUpdateAgent),
                    )
                  : null,
            ),
            if (d['update'] is Map && d['agent'] == 'behind')
              _updateRow(l, (d['update'] as Map).cast<String, Object?>()),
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
                        about[key] == true ? PsIcons.check : PsIcons.x,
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
              icon: PsIcons.user,
              title: l.deviceOwner,
              subtitle: d['owner'] as String? ?? '',
            ),
            SettingsLink(
              icon: PsIcons.shareNetwork,
              title: l.deviceSharedWith,
              subtitle: shared.isEmpty ? l.deviceNobody : shared.join(', '),
              onTap: manage ? () => unawaited(_share()) : () {},
            ),
          ],
        ),
      if (manage && !temporary)
        SettingsGroup(
          title: l.deviceActions,
          children: <Widget>[
            SettingsRow(
              icon: PsIcons.bug,
              title: l.deviceDiag,
              subtitle: switch (diagnostics) {
                'keep' => windows ? l.deviceDiagKept : l.deviceDiagKeptJournal,
                'hour' => l.deviceDiagUntil(
                  whenText(context, (d['diagnostics_until'] as num).toInt()),
                ),
                _ => l.deviceDiagBody,
              },
              below: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: <ButtonSegment<String>>[
                  ButtonSegment<String>(
                    value: 'off',
                    label: Text(l.deviceDiagOff),
                  ),
                  ButtonSegment<String>(
                    value: 'hour',
                    label: Text(l.deviceDiagOn),
                  ),
                  ButtonSegment<String>(
                    value: 'keep',
                    label: Text(l.deviceDiagKeep),
                  ),
                ],
                selected: <String>{diagnostics},
                onSelectionChanged: _busy
                    ? null
                    : (v) => unawaited(_diagnostics(v.first)),
              ),
            ),
            SettingsLink(
              icon: PsIcons.article,
              title: l.deviceLog,
              subtitle: online ? l.deviceLogBody : l.deviceLogOffline,
              onTap: online && !_busy ? () => unawaited(_log()) : () {},
            ),
            SettingsLink(
              icon: PsIcons.trash,
              title: l.deviceRemove,
              onTap: () => unawaited(_remove()),
            ),
          ],
        ),
      if (manage)
        SettingsGroup(
          title: l.deviceHistory,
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
                icon: PsIcons.caretDown,
                title: l.deviceShowAll(history.length),
                onTap: () => setState(() => _allHistory = true),
              ),
          ],
        ),
    ];
  }

  /// Where an update it was told to make has got to.
  Widget _updateRow(AppLocalizations l, Map<String, Object?> u) {
    final percent = (u['percent'] as num?)?.toInt();
    final failed = u['state'] == 'failed';
    final text = switch (u['state']) {
      'sent' => u['silent'] == true ? l.updSentSilent : l.updSent,
      'downloading' =>
        percent == null ? l.updDownloadingNow : l.updDownloading(percent),
      'verifying' => l.updVerifying,
      'waiting' => l.updWaiting,
      'installing' => l.updInstalling,
      'failed' => l.updFailed,
      _ => '',
    };
    return SettingsRow(
      icon: failed ? PsIcons.warningCircle : PsIcons.arrowCircleUp,
      iconColor: failed ? Theme.of(context).colorScheme.error : null,
      title: l.deviceUpdateTitle,
      subtitle: failed && '${u['detail'] ?? ''}'.isNotEmpty
          ? '$text: ${u['detail']}'
          : text,
      below: u['state'] == 'downloading' && percent != null
          ? LinearProgressIndicator(value: percent / 100)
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
      icon: PsIcons.frameCorners,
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
      below: running ? const LinearProgressIndicator() : null,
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

/// Who a computer is shared with, and what each may do with it.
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
  return await showDialog<bool>(
        context: context,
        builder: (_) => _ShareDialog(server, device!),
      ) ==
      true;
}

/// Tells computer [id]'s agent to update, when nobody's connected.
Future<void> updateComputerAgent(
  BuildContext context,
  PeriscopeServer server,
  int id,
) => attempt(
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

class _ShareDialog extends StatefulWidget {
  const _ShareDialog(this.server, this.device);
  final PeriscopeServer server;
  final Map<String, Object?> device;

  @override
  State<_ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends State<_ShareDialog> {
  static const int control = 1, files = 2, clipboard = 4;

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

  Widget _person(AppLocalizations l, Map<String, Object?> p) {
    final id = (p['id'] as num).toInt();
    final on = _rights.containsKey(id);
    final bits = _rights[id] ?? 7;
    FilterChip chip(String label, int bit) => FilterChip(
      label: Text(label),
      selected: bits & bit != 0,
      onSelected: !on || _busy
          ? null
          : (v) => setState(() => _rights[id] = v ? bits | bit : bits & ~bit),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: on,
          onChanged: _busy
              ? null
              : (v) => setState(() {
                  if (v == true) {
                    _rights[id] = 7;
                  } else {
                    _rights.remove(id);
                  }
                }),
          title: Text(p['name'] as String),
          subtitle: Text('${p['username']}'),
        ),
        if (on)
          Padding(
            padding: const EdgeInsets.only(bottom: Tk.s2),
            child: Wrap(
              spacing: Tk.s2,
              children: <Widget>[
                chip(l.rightControl, control),
                chip(l.rightFiles, files),
                chip(l.rightClipboard, clipboard),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final people = _people;
    return AlertDialog(
      title: Text(l.shareTitle(widget.device['name'] as String)),
      content: SizedBox(
        width: 420,
        child: people == null
            ? Padding(
                padding: const EdgeInsets.all(Tk.s5),
                child: _error == null
                    ? const Center(child: CircularProgressIndicator())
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
                    Text(l.shareBody),
                    const SizedBox(height: Tk.s3),
                    if (people.isEmpty) Text(l.shareNobody),
                    for (final p in people) _person(l, p),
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
          _links = <Map<String, Object?>>[
            for (final x in (r['links'] as List? ?? const <Object?>[]))
              (x as Map).cast<String, Object?>(),
          ];
        });
      }
    } on Object {
      // Not shown when it can't be loaded.
    }
  }

  Future<void> _make() async {
    final choice = await showDialog<_LinkChoice>(
      context: context,
      builder: (_) => const _LinkDialog(),
    );
    if (choice == null || !mounted) return;
    try {
      final r = await widget.server.api(
        'POST',
        '/devices/${widget.id}/share-links',
        body: <String, Object?>{'minutes': choice.minutes, 'ask': choice.ask},
      ) as Map;
      if (!mounted) return;
      final url = '${r['url']}';
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.shareLinkCopied)));
      await _load();
    } on ServerException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _off(String token) async {
    try {
      await widget.server.api('DELETE', '/share-links/$token');
      await _load();
    } on ServerException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final when = DateFormat.MMMd().add_jm();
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
        for (final x in _links)
          SettingsRow(
            icon: PsIcons.clock,
            title: l.shareLinkUntil(
              when.format(
                DateTime.fromMillisecondsSinceEpoch(
                  ((x['expires'] as num?) ?? 0).toInt() * 1000,
                ),
              ),
            ),
            subtitle: <String>[
              if (x['uses_left'] != null)
                l.shareLinkUsesLeft('${x['uses_left']}'),
              if (x['ask'] == false) l.shareLinkNoAsk,
              '${x['by']}',
            ].join(' · '),
            trailing: TextButton(
              onPressed: () => unawaited(_off('${x['token']}')),
              child: Text(l.shareLinkOff),
            ),
          ),
      ],
    );
  }
}

class _LinkChoice {
  const _LinkChoice(this.minutes, this.ask);
  final int minutes;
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
      title: Text(l.shareLinkMake),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l.shareLinkDialogBody),
            const SizedBox(height: Tk.s4),
            DropdownButtonFormField<int>(
              icon: const Icon(PsIcons.caretDown, size: 18),
              initialValue: _minutes,
              decoration: InputDecoration(labelText: l.shareLinkWorksFor),
              items: <DropdownMenuItem<int>>[
                for (final e in options.entries)
                  DropdownMenuItem<int>(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _minutes = v ?? _minutes),
            ),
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
              Navigator.of(context).pop(_LinkChoice(_minutes, _ask)),
          child: Text(l.shareLinkMakeCopy),
        ),
      ],
    );
  }
}

/// A disk's name, as the web console's computer page has it (diskName in
/// DeviceDetail.svelte): Windows by letter and volume name, the one Windows
/// is on marked; Linux the system's disk, and the home folder's when it's
/// another one.
String diskName(AppLocalizations l, Map<Object?, Object?> disk) {
  final path = '${disk['path'] ?? ''}';
  final letter = RegExp(r'^([A-Za-z]:)[\\/]?$').firstMatch(path);
  if (letter != null) {
    final label = '${disk['label'] ?? ''}'.trim();
    final name = '${letter[1]!.toUpperCase()}${label.isEmpty ? '' : ' $label'}';
    return disk['system'] == true ? l.deviceDiskSystemTag(name) : name;
  }
  return path == '/' ? l.deviceDiskSystem : l.deviceDiskHome;
}
