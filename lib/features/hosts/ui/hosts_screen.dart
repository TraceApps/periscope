import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../server/help_someone.dart';
import '../../server/manage/computer_screen.dart';
import '../../server/manage/share_folder.dart';
import '../../server/server_addresses.dart';
import '../../server/same_computer.dart';
import '../../server/server_banner.dart';
import '../../server/periscope_server.dart';
import '../../files/files_host.dart';
import '../os_detection.dart';
import '../../../app/app_commands.dart';
import '../../../app/shell_menu.dart';
import '../../../app/app_scope.dart';
import '../../../core/widgets/edge_fade.dart';
import '../../../core/widgets/settings_widgets.dart' show sectionHeadingStyle;
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../model/host.dart';
import '../../discovery/discovery_screen.dart';
import '../../sessions/session_manager.dart';
import '../../tunnels/tunnels_screen.dart';
import '../../wake/wake_dialog.dart';
import '../../wake/mac_finder.dart';
import '../../wake/mac_learning.dart';
import '../../wake/wake_screen.dart';
import '../../wake/wake_sender.dart';
import '../../wake/wake_setup.dart';
import 'host_editor.dart';
import '../../power/power_sheet.dart';
import '../../../core/settings/settings_store.dart';
import '../../../core/widgets/periscope_mark.dart';
import '../../../core/widgets/motion.dart';
import 'host_card.dart';
import 'status_dot.dart';
import '../../../l10n/l10n.dart';
import 'quick_connect.dart';
import '../../shortcuts/launcher_shortcuts.dart';
import '../../backup/backup_settings.dart';
import '../../backup/shared_hosts.dart';
import '../../import/import_flow.dart';
import '../../../core/widgets/adaptive.dart';

class HostsScreen extends StatefulWidget {
  const HostsScreen({super.key});

  @override
  State<HostsScreen> createState() => _HostsScreenState();
}

class _HostsScreenState extends State<HostsScreen> {
  final Map<String, Reachability> _status = <String, Reachability>{};
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  /// Keeps the search field (and its focus) when a wider window moves it
  /// beside the filters.
  final GlobalKey _searchKey = GlobalKey();
  StreamSubscription<AppCommand>? _commands;
  bool _probing = false;

  /// Cards make an entrance while the screen first fills, and simply appear
  /// after that, when scrolled into view or filtered back in.
  bool _entering = true;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _entering = false);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The server's computers, kept fresh while the list is up.
      _server = AppScope.of(context).server?..watch();
      if (AppScope.of(context).settings.probeOnLaunch) _refresh();
      // A shortcut or the tile may have started the app.
      _onHostRequests();
    });
    HostRequests.instance.addListener(_onHostRequests);
    _commands = appCommands.stream.listen((c) {
      if (!mounted) return;
      switch (c) {
        case AppCommand.search:
          _searchFocus.requestFocus();
          _search.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _search.text.length,
          );
        case AppCommand.addHost:
          unawaited(_addHost());
      }
    });
  }

  PeriscopeServer? _server;

  @override
  void dispose() {
    _server?.unwatch();
    HostRequests.instance.removeListener(_onHostRequests);
    unawaited(_commands?.cancel());
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Carries out what a launcher shortcut or the Quick Settings tile asked.
  Future<void> _onHostRequests() async {
    if (!mounted) return;
    final scope = AppScope.of(context);
    for (final (kind, id) in HostRequests.instance.take()) {
      if (kind == HostRequestKind.link) {
        await _openLink(id);
        if (!mounted) return;
        continue;
      }
      final host = scope.hosts.hosts.where((h) => h.id == id).firstOrNull;
      if (host == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.shortcutHostGone)));
        continue;
      }
      switch (kind) {
        case HostRequestKind.connect:
          await _connect(host);
        case HostRequestKind.wake:
          await _wake(host);
        case HostRequestKind.link:
          break;
      }
      if (!mounted) return;
    }
  }

  /// An `ssh://`, `vnc://` or `rdp://` link: a saved host for that machine
  /// connects; anything else opens in Quick Connect to check first.
  Future<void> _openLink(String link) async {
    final target = linkTarget(link);
    final parsed = target == null ? null : QuickTarget.parse(target);
    debugPrint('LINK $link -> ${target ?? 'unreadable'}');
    if (parsed == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.linkUnreadable)));
      return;
    }
    final protocol = parsed.protocol;
    final saved = AppScope.of(context).hosts.hosts.where(
      (h) =>
          h.address.toLowerCase() == parsed.address.toLowerCase() &&
          (protocol == null || h.protocol == protocol) &&
          h.port == (parsed.port ?? h.protocol.defaultPort) &&
          (parsed.username == null || h.username == parsed.username),
    );
    if (saved.firstOrNull case final host?) {
      await _connect(host);
    } else {
      await showQuickConnect(context, initial: target!);
    }
  }

  Future<void> _refresh() async {
    final scope = AppScope.of(context);
    unawaited(scope.server?.refresh());
    final shared = <Host>[for (final s in _sharedHere()) s.host];
    if (scope.hosts.hosts.isEmpty && shared.isEmpty) return;
    setState(() => _probing = true);
    final results = await scope.probe.probeAll(scope.hosts.hosts);
    final theirs = await scope.probe.probeAll(shared);
    if (!mounted) return;
    setState(() {
      _status
        ..clear()
        ..addAll(results)
        ..addAll(theirs);
      _probing = false;
    });
    unawaited(LauncherShortcuts.reportStatus(results));
    unawaited(_learnMacs(results));
  }

  /// Fills in MAC addresses for machines that just answered, so they can be
  /// woken later without anyone looking the address up; see [MacFinder].
  Future<void> _learnMacs(Map<String, Reachability> results) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    for (final host in scope.hosts.hosts.toList()) {
      if (results[host.id] != Reachability.reachable) continue;
      // And what it runs, for the logo on its card.
      await learnOsQuietly(scope, host);
      if (host.canWake || !mounted) continue;
      final learned = await learnMacQuietly(scope, host);
      if (learned == null || !mounted) continue;
      messenger.showSnackBar(
        SnackBar(content: Text(l.wakeLearnedMac(learned.label))),
      );
    }
  }

  /// Asks first when the user has turned that on. A machine waking on its own
  /// is surprising enough that some people want every wake to be deliberate.
  Future<bool> _confirmWake(Host host, {required bool thenConnect}) async {
    if (!AppScope.of(context).settings.confirmBeforeWake) return true;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          thenConnect
              ? context.l10n.hostsWakeAndConnectTitle
              : context.l10n.hostsWakeTitle,
        ),
        content: Text(
          thenConnect
              ? context.l10n.hostsWakeAndConnectBody(host.label)
              : context.l10n.hostsWakeBody(host.label),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              thenConnect
                  ? context.l10n.hostsWakeAndConnect
                  : context.l10n.commonWake,
            ),
          ),
        ],
      ),
    );
    return go == true && mounted;
  }

  Future<void> _wake(Host host) async {
    final messenger = ScaffoldMessenger.of(context);

    if (!await _confirmWake(host, thenConnect: false)) return;
    if (!mounted) return;

    final sender = WakeSender(context, host);
    final result = await sender.send();
    sender.close();

    if (!mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              result.sent
                  ? context.l10n.hostsWakeSent(host.label)
                  : context.l10n.hostsWakeFailed('${result.error}'),
            ),
            if (result.sent) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                result.targets.join('  '),
                style: monoStyle(context, size: 11),
              ),
              if (result.arpCaveat) ...<Widget>[
                const SizedBox(height: Tk.s1),
                Text(
                  context.l10n.hostsArpCaveat,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ],
        ),
      ),
    );
    if (result.sent) unawaited(_watchWake(host));
  }

  /// Hosts woken and not yet answering: their cards say so.
  final Set<String> _waking = <String>{};

  /// After a wake packet, checks on [host] every couple of seconds until it
  /// answers (then says so, with Connect) or a minute and a half goes by
  /// (then says it hasn't, with Wake Again): so it's never a guess whether
  /// the wake worked.
  Future<void> _watchWake(Host host) async {
    if (!_waking.add(host.id)) return;
    setState(() {});
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    var state = Reachability.unknown;
    final until = DateTime.now().add(const Duration(seconds: 90));
    while (mounted && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      state = await scope.probe.probe(host);
      if (!mounted) return;
      setState(() => _status[host.id] = state);
      if (state == Reachability.reachable) break;
    }
    if (!mounted) return;
    setState(() => _waking.remove(host.id));
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      state == Reachability.reachable
          ? SnackBar(
              content: Text(l.hostsAwake(host.label)),
              action: SnackBarAction(
                label: l.commonConnect,
                onPressed: () => _connect(host),
              ),
            )
          : SnackBar(
              duration: const Duration(seconds: 10),
              content: Text(l.hostsNotAwake(host.label)),
              action: SnackBarAction(
                label: l.hostsWakeAgain,
                onPressed: () => _wake(host),
              ),
            ),
    );
  }

  /// Makes sure a wakeable host is up before connecting to it. Returns false
  /// if the user gave up waiting.
  Future<bool> _ensureAwake(Host host) async {
    final scope = AppScope.of(context);
    // Waking goes to the host itself, which a tunnelled host cannot be
    // reached by directly.
    if (!host.canWake ||
        !scope.settings.wakeOnConnect ||
        host.jumpHostId != null) {
      return true;
    }
    // Trust a fresh "reachable"; anything else is worth a quick look, since
    // a probe of a host that is up returns in milliseconds.
    if (_status[host.id] == Reachability.reachable) return true;
    final state = await scope.probe.probe(host);
    if (!mounted) return false;
    setState(() => _status[host.id] = state);
    if (state == Reachability.reachable) return true;

    if (!await _confirmWake(host, thenConnect: true)) return false;
    if (!mounted) return false;
    final go = await wakeAndWaitFor(context, host);
    if (!mounted) return false;
    if (go) unawaited(_refreshOne(host));
    return go;
  }

  void _openWake() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => WakeScreen(
        onWake: _wake,
        onSetUp: (host) => _act(host, HostAction.setUpWake),
      ),
    ),
  );

  Future<void> _refreshOne(Host host) async {
    final state = await AppScope.of(context).probe.probe(host);
    if (mounted) setState(() => _status[host.id] = state);
  }

  /// A computer, with a keyboard and a mouse: Enter in the search connects
  /// to the first match (a phone keyboard's Done only puts it away), and
  /// hosts drag onto a group's heading to move there.
  static bool get _isComputer => switch (defaultTargetPlatform) {
    TargetPlatform.linux ||
    TargetPlatform.windows ||
    TargetPlatform.macOS => true,
    _ => false,
  };

  Future<void> _connect(Host host) async {
    if (host.protocol.overSsh &&
        (host.username == null || host.username!.isEmpty)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.hostsNeedsUsername)),
        );
      return;
    }

    if (host.fromServer) {
      // On or not, as the server knows; nothing to wake from here.
      if (_status[host.id] != Reachability.reachable) {
        final canWake =
            AppScope.of(context).server?.deviceFor(host)?.canWake ?? false;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                canWake
                    ? context.l10n.serverOfflineWake(host.label)
                    : context.l10n.serverOffline(host.label),
              ),
              action: canWake
                  ? SnackBarAction(
                      label: context.l10n.commonWake,
                      onPressed: () => unawaited(_wakeServer(host)),
                    )
                  : null,
            ),
          );
        return;
      }
    } else if (!await _ensureAwake(host) || !mounted) {
      return;
    }

    AppScope.of(context).sessions.open(host, switch (host.protocol) {
      Protocol.ssh => SessionKind.terminal,
      // A file server opens its files.
      Protocol.sftp => SessionKind.files,
      Protocol.rdp || Protocol.vnc || Protocol.agent => SessionKind.desktop,
    });
  }

  /// Asks the server to wake one of its computers, then watches the list for
  /// it to come up.
  Future<void> _wakeServer(Host host) async {
    final server = AppScope.of(context).server;
    final id = int.tryParse(
      host.id.substring(PeriscopeServer.hostPrefix.length),
    );
    if (server == null || id == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    try {
      await server.api('POST', '/devices/$id/wake');
    } on ServerException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l.deviceWakeSent)));
    // The list refreshes by itself while it shows; this just asks sooner.
    for (var i = 0; i < 24 && mounted; i++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      await server.refresh();
      if (server.deviceFor(host)?.online ?? false) return;
    }
  }

  Future<void> _openFiles(Host host) async {
    if (!await _ensureAwake(host) || !mounted) return;
    final scope = AppScope.of(context);
    scope.sessions.open(
      filesHostFor(scope.hosts.hosts, host),
      SessionKind.files,
    );
  }

  /// Which quick filter is on. Status and protocol filters combine with
  /// each other and with the search text.
  bool _onlineOnly = false;
  final Set<Protocol> _protocols = <Protocol>{};
  final Set<String> _tags = <String>{};

  bool get _filtering =>
      _search.text.trim().isNotEmpty ||
      _onlineOnly ||
      _protocols.isNotEmpty ||
      _tags.isNotEmpty;

  List<Host> _filtered(List<Host> hosts) {
    final q = _search.text.trim().toLowerCase();
    final sort = AppScope.of(context).settings.hostSort;
    final added = <String, int>{
      for (var i = 0; i < hosts.length; i++) hosts[i].id: i,
    };
    int rank(Host h) => switch (_status[h.id]) {
      Reachability.reachable => 0,
      Reachability.sleeping => 1,
      Reachability.unknown || null => 2,
      Reachability.unreachable => 3,
    };
    int compare(Host a, Host b) {
      // Favorites first, whatever the order below them.
      if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
      final byKey = switch (sort) {
        HostSort.name => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
        HostSort.recent => switch ((a.lastConnected, b.lastConnected)) {
          (null, null) => 0,
          (null, _) => 1,
          (_, null) => -1,
          (final x?, final y?) => y.compareTo(x),
        },
        HostSort.status => rank(a).compareTo(rank(b)),
        HostSort.added => 0,
      };
      return byKey != 0 ? byKey : added[a.id]!.compareTo(added[b.id]!);
    }

    return hosts.where((h) {
      if (_onlineOnly && _status[h.id] != Reachability.reachable) {
        return false;
      }
      if (_protocols.isNotEmpty && !_protocols.contains(h.protocol)) {
        return false;
      }
      if (_tags.isNotEmpty && !h.tags.any(_tags.contains)) return false;
      if (q.isEmpty) return true;
      return h.label.toLowerCase().contains(q) ||
          h.address.toLowerCase().contains(q) ||
          '${h.address}:${h.port}'.toLowerCase().contains(q) ||
          h.tags.any((t) => t.toLowerCase().contains(q)) ||
          (h.notes?.toLowerCase().contains(q) ?? false) ||
          (h.os?.name.toLowerCase().contains(q) ?? false);
    }).toList()..sort(compare);
  }

  /// The list in sections by group, once any host has one. A search shows
  /// its matches together instead: they are what is being looked for.
  List<_Section> _sections(
    List<Host> hosts,
    Set<String> collapsed,
    List<Host> fromServer,
    List<Host> shared,
  ) {
    final saved = _savedSections(hosts, collapsed);
    final server = AppScope.of(context).server;
    final more = <_Section>[];
    var start = saved.fold(0, (n, s) => n + s.hosts.length);
    if (fromServer.isNotEmpty && server != null) {
      final name = server.title;
      more.add(
        _Section(
          null,
          name,
          fromServer,
          collapsed.contains(name),
          start,
          fromServer: true,
        ),
      );
      start += fromServer.length;
    }
    // Others' hosts last, in their own section, by who shared them.
    if (shared.isNotEmpty) {
      final name = tr.hostsSharedWithYou;
      more.add(
        _Section(
          null,
          name,
          shared,
          collapsed.contains(name),
          start,
          shared: true,
        ),
      );
    }
    if (more.isEmpty) return saved;
    return <_Section>[...saved.where((s) => s.hosts.isNotEmpty), ...more];
  }

  /// The hosts others shared with this person, while signed in with the web
  /// console's hosts kept in step (what fetches them).
  List<SharedHost> _sharedHere() =>
      _sharingOn ? AppScope.of(context).shared!.shared : const <SharedHost>[];

  bool get _sharingOn {
    final scope = AppScope.of(context);
    final shared = scope.shared;
    return shared != null &&
        (scope.server?.signedIn ?? false) &&
        scope.settings.syncWeb &&
        shared.heldFor(scope.settings.serverKey);
  }

  List<_Section> _savedSections(List<Host> hosts, Set<String> collapsed) {
    final groups = AppScope.of(context).hosts.allGroups;
    if (groups.isEmpty ||
        !AppScope.of(context).settings.showGroups ||
        _search.text.trim().isNotEmpty) {
      return <_Section>[_Section(null, null, hosts, false, 0)];
    }
    final out = <_Section>[];
    var start = 0;
    void add(String? group, String name, List<Host> list) {
      if (list.isEmpty) return;
      out.add(_Section(group, name, list, collapsed.contains(name), start));
      start += list.length;
    }

    for (final g in groups) {
      add(g, g, hosts.where((h) => h.group == g).toList());
    }
    add(null, tr.hostsUngrouped, hosts.where((h) => h.group == null).toList());
    return out;
  }

  Future<void> _renameGroup(String group) async {
    final name = await _askGroupName(
      context,
      title: context.l10n.hostsGroupRenameTitle(group),
      initial: group,
      action: context.l10n.commonRename,
    );
    if (name == null || name == group || !mounted) return;
    final settings = AppScope.of(context).settings;
    final wasCollapsed = settings.collapsedGroups.contains(group);
    await AppScope.of(context).hosts.renameGroup(group, name);
    if (wasCollapsed) {
      await settings.setGroupCollapsed(group, false);
      await settings.setGroupCollapsed(name, true);
    }
  }

  Future<void> _moveToGroup(Host host) async {
    final hosts = AppScope.of(context).hosts;
    final l = context.l10n;
    final choice = await showDialog<(bool, String?)>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l.hostMoveToGroupTitle(host.label)),
        children: <Widget>[
          for (final g in hosts.allGroups)
            _GroupOption(
              icon: Icons.workspaces_outlined,
              label: g,
              selected: host.group == g,
              onTap: () => Navigator.of(ctx).pop((true, g)),
            ),
          _GroupOption(
            icon: Icons.remove_circle_outline_rounded,
            label: l.hostNoGroup,
            selected: host.group == null,
            onTap: () => Navigator.of(ctx).pop((true, null)),
          ),
          const Divider(),
          _GroupOption(
            icon: Icons.add_rounded,
            label: l.hostNewGroup,
            selected: false,
            onTap: () => Navigator.of(ctx).pop((false, null)),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    var (picked, group) = choice;
    if (!picked) {
      group = await _askGroupName(
        context,
        title: l.hostNewGroup,
        action: l.commonMove,
      );
      if (group == null || !mounted) return;
    }
    await hosts.update(host.copyWith(group: group, clearGroup: group == null));
  }

  /// [child], picked up by a drag on a computer to drop on a group's
  /// heading.
  /// Hosts two to a row, one each side of a foldable's crease: [widths]
  /// are the left and right columns, [height] a card's (null: as tall as
  /// the taller row of text).
  Widget _splitRows({
    required int count,
    required (double, double) widths,
    required double? height,
    required double gap,
    required Widget Function(int index) cell,
  }) {
    return SliverList.separated(
      itemCount: (count / 2).ceil(),
      separatorBuilder: (_, _) => SizedBox(height: gap),
      itemBuilder: (context, r) {
        Widget side(int k, double w) {
          final j = r * 2 + k;
          return SizedBox(width: w, child: j < count ? cell(j) : null);
        }

        final row = Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            side(0, widths.$1),
            const SizedBox(width: Tk.s4),
            side(1, widths.$2),
          ],
        );
        return height == null
            ? IntrinsicHeight(child: row)
            : SizedBox(height: height, child: row);
      },
    );
  }

  Widget _draggableHost(
    Host host, {
    required bool enabled,
    required Widget child,
  }) {
    if (!enabled) return child;
    final c = PsColors.of(context);
    return Draggable<Host>(
      data: host,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Tk.s3,
            vertical: Tk.s2,
          ),
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            borderRadius: BorderRadius.circular(Tk.radius),
            border: Border.all(color: c.accent),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.3),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.drag_indicator_rounded, size: 16, color: c.textFaint),
              const SizedBox(width: Tk.s2),
              Text(host.label, style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: child),
      child: child,
    );
  }

  /// A host dropped on a group's heading moves there (Other Hosts: out of
  /// any group).
  Future<void> _dropInGroup(Host host, String? group) async {
    if (host.group == group) return;
    final hosts = AppScope.of(context).hosts;
    final latest = hosts.hosts.where((h) => h.id == host.id).firstOrNull;
    if (latest == null) return;
    await hosts.update(
      latest.copyWith(group: group, clearGroup: group == null),
    );
  }

  void _clearFilters() => setState(() {
    _search.clear();
    _onlineOnly = false;
    _protocols.clear();
    _tags.clear();
  });

  /// Quick Connect to [address]; the search is cleared once it opens a
  /// session, since the address has done its job there.
  Future<void> _quickConnect(String address) async {
    final sessions = AppScope.of(context).sessions;
    final before = sessions.openedGeneration;
    await showQuickConnect(context, initial: address);
    if (mounted && sessions.openedGeneration != before) {
      setState(_search.clear);
    }
  }

  /// Hosts from another app, or everything from a Periscope backup.
  Future<void> _import() async {
    final l = context.l10n;
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.move_to_inbox_rounded),
              title: Text(l.importFiles),
              subtitle: Text(l.importFilesBody),
              onTap: () => Navigator.of(ctx).pop(0),
            ),
            ListTile(
              leading: const Icon(Icons.settings_backup_restore_rounded),
              title: Text(l.backupRestore),
              subtitle: Text(l.backupRestoreBody),
              onTap: () => Navigator.of(ctx).pop(1),
            ),
            const SizedBox(height: Tk.s3),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 0) {
      await importFromFiles(context);
    } else {
      await restoreFromBackup(context);
    }
  }

  Future<void> _addHost() async {
    if (await showHostEditor(context)) unawaited(_refresh());
  }

  void _findHosts() => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const DiscoveryScreen()));

  Future<void> _act(Host host, HostAction action) async {
    final scope = AppScope.of(context);
    switch (action) {
      case HostAction.connect:
        await _connect(host);
      case HostAction.goToSession:
        // open() brings the existing tab forward, and the view with it.
        final s = scope.sessions.sessions
            .where((s) => s.host.id == host.id)
            .firstOrNull;
        if (s != null) scope.sessions.open(s.host, s.kind);
      case HostAction.disconnect:
        for (final s
            in scope.sessions.sessions
                .where((s) => s.host.id == host.id)
                .toList()) {
          if (!mounted) return;
          await requestCloseSession(context, s);
        }
      case HostAction.wake:
        await (host.fromServer ? _wakeServer(host) : _wake(host));
      case HostAction.openRelated:
        final device = scope.server?.deviceFor(host);
        if (device == null) return;
        final local = localHostsFor(device, scope.hosts.hosts);
        if (local.isEmpty) return;
        final pick = local.length == 1
            ? local.first
            : await showDialog<Host>(
                context: context,
                builder: (ctx) => SimpleDialog(
                  title: Text(context.l10n.hostAlsoSaved),
                  children: <Widget>[
                    for (final h in local)
                      SimpleDialogOption(
                        onPressed: () => Navigator.of(ctx).pop(h),
                        child: Text('${h.label} (${h.protocol.label})'),
                      ),
                  ],
                ),
              );
        if (pick != null && mounted) await _connect(pick);
      case HostAction.viaServer:
        final server = scope.server;
        final device = server == null
            ? null
            : serverComputerFor(host, server.devices);
        final through = device == null
            ? null
            : server!.hosts
                  .where(
                    (h) => h.id == '${PeriscopeServer.hostPrefix}${device.id}',
                  )
                  .firstOrNull;
        if (through != null) await _connect(through);
      case HostAction.computerPage:
        final id = int.tryParse(
          host.id.substring(PeriscopeServer.hostPrefix.length),
        );
        if (id != null) {
          await Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => ComputerScreen(id)));
        }
      case HostAction.files:
        await _openFiles(host);
      case HostAction.tunnels:
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TunnelsScreen(hostId: host.id),
          ),
        );
      case HostAction.setUpWake:
        final result = await showWakeSetup(context, host);
        if (result == WakeSetupResult.savedAndWake && mounted) {
          final updated = scope.hosts.hosts
              .where((h) => h.id == host.id)
              .firstOrNull;
          if (updated != null) await _wake(updated);
        }
      case HostAction.edit:
        if (await showHostEditor(context, existing: host)) {
          unawaited(_refresh());
        }
      case HostAction.duplicate:
        final copy = await scope.hosts.duplicate(host);
        // The copy shares everything but its secrets, which live per host.
        final password = await scope.vault.password(host.id);
        if (password != null) await scope.vault.setPassword(copy.id, password);
        if (mounted) {
          setState(
            () => _status[copy.id] = _status[host.id] ?? Reachability.unknown,
          );
        }
      case HostAction.power:
        final done = await showPower(context, host);
        // Give it a moment to go, then show where it stands.
        if (done != null && mounted) {
          await Future<void>.delayed(const Duration(seconds: 8));
          if (mounted) await _refreshOne(host);
        }
      case HostAction.moveToGroup:
        await _moveToGroup(host);
      case HostAction.favorite:
        await scope.hosts.update(host.copyWith(favorite: !host.favorite));
      case HostAction.addToHome:
        final messenger = ScaffoldMessenger.of(context);
        final failed = context.l10n.hostAddToHomeFailed;
        if (!await LauncherShortcuts.pin(host, context.l10n)) {
          messenger.showSnackBar(SnackBar(content: Text(failed)));
        }
      case HostAction.share:
        final server = scope.server;
        if (server == null) return;
        final on = await showShareHost(context, server, host);
        if (on != null) scope.shared?.markSharedOut(host.id, on);
      case HostAction.saveCopy:
        // The owner's host, as one's own: where it is and who to sign in as,
        // under a new id, in no group (theirs mean nothing here).
        final copy = Host.fromJson(<String, Object?>{
          ...host.toJson(),
          'id': const Uuid().v4(),
          'group': null,
          'lastConnected': null,
          'modified': DateTime.now().toUtc().toIso8601String(),
        });
        await scope.hosts.restore(<Host>[copy]);
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(context.l10n.hostSavedCopy(host.label))),
          );
      case HostAction.delete:
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(context.l10n.hostsDeleteTitle(host.label)),
            content: Text(context.l10n.hostsDeleteBody),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(context.l10n.commonCancel),
              ),
              FilledButton(
                style: dangerButtonStyle(ctx),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(context.l10n.commonDelete),
              ),
            ],
          ),
        );
        if (go != true) return;
        await scope.tunnels.stopAll(host);
        await scope.vault.forget(host.id);
        await scope.previews.forget(host.id);
        await scope.hosts.remove(host.id);
    }
  }

  bool _useGrid(double width) =>
      switch (AppScope.of(context).settings.hostLayout) {
        HostLayout.grid => true,
        HostLayout.list || HostLayout.dense => false,
        HostLayout.auto => width >= 560,
      };

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            scope.hosts,
            scope.tunnels,
            scope.previews,
            scope.settings,
            // For the Connected tag.
            scope.sessions,
            ?scope.server,
            ?scope.shared,
          ]),
          builder: (context, _) {
            if (!scope.hosts.isLoaded) {
              return const Center(child: CircularProgressIndicator());
            }
            final all = scope.hosts.hosts;
            // The Periscope Server's computers, on or off as it says.
            final server = scope.server;
            final serverAll = server?.hosts ?? const <Host>[];
            for (final h in serverAll) {
              _status[h.id] = server!.statusOf(h);
            }
            final fromServer = _filtered(serverAll);
            final hosts = _filtered(all);
            final byId = <String, Host>{for (final h in all) h.id: h};
            // Others' hosts, kept together by who shared them.
            final sharedHere = _sharedHere();
            final owners = <String, String>{
              for (final s in sharedHere) s.host.id: s.owner,
            };
            final sharedAll = <Host>[for (final s in sharedHere) s.host];
            final order = <String, int>{
              for (final (i, h) in sharedAll.indexed) h.id: i,
            };
            final shared = _filtered(sharedAll)
              ..sort((a, b) => order[a.id]!.compareTo(order[b.id]!));
            final sections = _sections(
              hosts,
              scope.settings.collapsedGroups,
              fromServer,
              shared,
            );
            // The Shared tag on this person's own hosts, as on the web.
            final sharesOut = _sharingOn ? scope.shared : null;

            return LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final wide = width >= 640;
                final pad = wide ? Tk.s6 : Tk.s4;
                final grid = _useGrid(width);
                final showPreviews = scope.settings.showPreviews;
                final dense = scope.settings.hostLayout == HostLayout.dense;
                // With groups on screen, a host dragged onto a heading moves
                // to that group (on a computer; a phone has Move to Group).
                final draggable =
                    _isComputer && sections.any((s) => s.name != null);
                // Every view the window's full width, whatever the screen
                // (a 4K monitor at 100% is 3840 wide): the views grow more
                // columns rather than leaving empty sides, and the header
                // doesn't jump when the view changes.
                final maxWidth = width;
                final inner = math.min(width, maxWidth) - 2 * pad;
                // Cards from 260 wide: two across an unfolded foldable,
                // three or four on a tablet.
                final columns = math.max(
                  1,
                  ((inner + Tk.s4) / (260 + Tk.s4)).floor(),
                );
                final cardWidth = (inner - (columns - 1) * Tk.s4) / columns;
                // List rows side by side on a wide window, each at least
                // 520 wide so a row stays one glance; Compact is a table
                // and keeps its one column.
                final listColumns = dense
                    ? 1
                    : math.max(1, ((inner + Tk.s4) / (520 + Tk.s4)).floor());
                // A book-style foldable: one column each side of the crease,
                // the gap between them on it, whatever the rail beside the
                // page does to the centering. Null elsewhere.
                final (double, double)? split = () {
                  final hinge = verticalHingeX(context);
                  if (hinge == null) return null;
                  final atHinge =
                      hinge - (MediaQuery.sizeOf(context).width - width);
                  final left = atHinge - Tk.s4 / 2 - pad;
                  final right = width - pad - (atHinge + Tk.s4 / 2);
                  if (left < 200 || right < 200) return null;
                  return (left, right);
                }();

                Widget card(Host host) => _draggableHost(
                  host,
                  enabled: draggable && !host.fromServer && !host.sharedWithMe,
                  child: HostCard(
                    key: ValueKey<String>(host.id),
                    host: host,
                    sharedBy: owners[host.id],
                    sharedOut: sharesOut?.isSharedOut(host.id) ?? false,
                    status: _status[host.id] ?? Reachability.unknown,
                    preview: showPreviews && !host.protocol.overSsh
                        ? scope.previews.previewFor(host.id)
                        : null,
                    terminalText: showPreviews && host.protocol == Protocol.ssh
                        ? scope.previews.textFor(host.id)
                        : null,
                    showPreview: showPreviews,
                    compact: !grid,
                    dense: dense,
                    waking: _waking.contains(host.id),
                    activeTunnels: scope.tunnels.activeCount(host),
                    via: host.jumpHostId == null ? null : byId[host.jumpHostId],
                    connected: scope.sessions.sessions.any(
                      (s) => s.host.id == host.id,
                    ),
                    onConnect: () => _connect(host),
                    onAction: (a) => _act(host, a),
                  ),
                );

                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: CustomScrollView(
                        slivers: <Widget>[
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              pad,
                              wide ? Tk.s5 : Tk.s3,
                              pad,
                              0,
                            ),
                            sliver: SliverToBoxAdapter(
                              child: _Header(
                                hosts: all,
                                status: _status,
                                probing: _probing,
                                wide: wide,
                                onRefresh: _refresh,
                                onAdd: _addHost,
                                onFind: _findHosts,
                                onWake: _openWake,
                              ),
                            ),
                          ),
                          if (all.isEmpty &&
                              serverAll.isEmpty &&
                              sharedAll.isEmpty)
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: _EmptyState(
                                onAdd: _addHost,
                                onFind: _findHosts,
                                onQuick: () => showQuickConnect(context),
                                onImport: _import,
                              ),
                            )
                          else ...<Widget>[
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                pad,
                                Tk.s4,
                                pad,
                                Tk.s3,
                              ),
                              sliver: SliverToBoxAdapter(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    if (server != null)
                                      ServerStatusBanner(server),
                                    _filterBar(context, all),
                                  ],
                                ),
                              ),
                            ),
                            if (QuickTarget.parse(_search.text) != null)
                              SliverPadding(
                                padding: EdgeInsets.fromLTRB(
                                  pad,
                                  0,
                                  pad,
                                  Tk.s3,
                                ),
                                sliver: SliverToBoxAdapter(
                                  child: _QuickConnectTile(
                                    address: _search.text.trim(),
                                    onTap: () =>
                                        _quickConnect(_search.text.trim()),
                                  ),
                                ),
                              ),
                            if (hosts.isEmpty &&
                                fromServer.isEmpty &&
                                shared.isEmpty &&
                                QuickTarget.parse(_search.text) == null)
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: _NoMatches(onClear: _clearFilters),
                              )
                            else
                              for (final (i, section)
                                  in sections.indexed) ...<Widget>[
                                if (section.name case final name?)
                                  SliverPadding(
                                    padding: EdgeInsets.fromLTRB(
                                      pad,
                                      i == 0 ? Tk.s1 : Tk.s3,
                                      pad,
                                      Tk.s2,
                                    ),
                                    sliver: SliverToBoxAdapter(
                                      child: _GroupHeader(
                                        name: name,
                                        group: section.group,
                                        icon: section.fromServer
                                            ? Icons.dns_outlined
                                            : section.shared
                                            ? Icons.people_outline_rounded
                                            : null,
                                        badge:
                                            section.fromServer && server != null
                                            ? ServerAddressPill(server)
                                            : null,
                                        onHelp:
                                            section.fromServer && server != null
                                            ? () => unawaited(
                                                showHelpSomeone(
                                                  context,
                                                  server,
                                                ),
                                              )
                                            : null,
                                        onDrop:
                                            draggable &&
                                                !section.fromServer &&
                                                !section.shared
                                            ? (host) => _dropInGroup(
                                                host,
                                                section.group,
                                              )
                                            : null,
                                        count: section.hosts.length,
                                        collapsed: section.collapsed,
                                        onToggle: () =>
                                            scope.settings.setGroupCollapsed(
                                              name,
                                              !section.collapsed,
                                            ),
                                        onRename:
                                            section.group == null ||
                                                section.fromServer
                                            ? null
                                            : () =>
                                                  _renameGroup(section.group!),
                                        onUngroup:
                                            section.group == null ||
                                                section.fromServer
                                            ? null
                                            : () => scope.hosts.renameGroup(
                                                section.group!,
                                                null,
                                              ),
                                        onShare:
                                            section.group == null ||
                                                section.fromServer ||
                                                server == null ||
                                                !scope.settings.syncWeb
                                            ? null
                                            : () => unawaited(
                                                showShareFolder(
                                                  context,
                                                  server,
                                                  section.group!,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                if (!section.collapsed)
                                  SliverPadding(
                                    padding: EdgeInsets.fromLTRB(
                                      pad,
                                      Tk.s1,
                                      pad,
                                      i == sections.length - 1 ? Tk.s7 : 0,
                                    ),
                                    sliver: split != null
                                        ? _splitRows(
                                            count: section.hosts.length,
                                            widths: split,
                                            // Tall enough for the wider
                                            // side's 16:9 preview.
                                            height: grid
                                                ? (showPreviews
                                                          ? split.$2 * 9 / 16 +
                                                                100
                                                          : 116) +
                                                      (hosts.any(
                                                            (h) =>
                                                                (h.notes ?? '')
                                                                    .trim()
                                                                    .isNotEmpty,
                                                          )
                                                          ? 18
                                                          : 0)
                                                : null,
                                            gap: grid
                                                ? Tk.s4
                                                : (dense ? Tk.s1 : Tk.s3),
                                            cell: (j) => Entrance(
                                              index: section.start + j,
                                              enabled: _entering,
                                              child: card(section.hosts[j]),
                                            ),
                                          )
                                        : grid
                                        ? SliverGrid(
                                            gridDelegate:
                                                SliverGridDelegateWithFixedCrossAxisCount(
                                                  crossAxisCount: columns,
                                                  mainAxisSpacing: Tk.s4,
                                                  crossAxisSpacing: Tk.s4,
                                                  // The preview is 16:9 of
                                                  // whatever width a column
                                                  // gets; the details below are
                                                  // fixed. A note line where any
                                                  // host has one.
                                                  mainAxisExtent:
                                                      (showPreviews
                                                          ? cardWidth * 9 / 16 +
                                                                100
                                                          : 116) +
                                                      (hosts.any(
                                                            (h) =>
                                                                (h.notes ?? '')
                                                                    .trim()
                                                                    .isNotEmpty,
                                                          )
                                                          ? 18
                                                          : 0),
                                                ),
                                            delegate:
                                                SliverChildBuilderDelegate(
                                                  (context, j) => Entrance(
                                                    index: section.start + j,
                                                    enabled: _entering,
                                                    child: card(
                                                      section.hosts[j],
                                                    ),
                                                  ),
                                                  childCount:
                                                      section.hosts.length,
                                                ),
                                          )
                                        : SliverList.separated(
                                            itemCount:
                                                (section.hosts.length /
                                                        listColumns)
                                                    .ceil(),
                                            separatorBuilder: (_, _) =>
                                                SizedBox(
                                                  height: dense ? Tk.s1 : Tk.s3,
                                                ),
                                            itemBuilder: (context, r) {
                                              Widget at(int j) => Entrance(
                                                index: section.start + j,
                                                enabled: _entering,
                                                child: card(section.hosts[j]),
                                              );
                                              if (listColumns == 1) {
                                                return at(r);
                                              }
                                              // A row of rows, as tall as its
                                              // tallest, so their edges line up.
                                              return IntrinsicHeight(
                                                child: Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment
                                                          .stretch,
                                                  children: <Widget>[
                                                    for (
                                                      var k = 0;
                                                      k < listColumns;
                                                      k++
                                                    ) ...<Widget>[
                                                      if (k > 0)
                                                        const SizedBox(
                                                          width: Tk.s4,
                                                        ),
                                                      Expanded(
                                                        child:
                                                            r * listColumns +
                                                                    k <
                                                                section
                                                                    .hosts
                                                                    .length
                                                            ? at(
                                                                r * listColumns +
                                                                    k,
                                                              )
                                                            : const SizedBox(),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              );
                                            },
                                          ),
                                  ),
                              ],
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _filterBar(BuildContext context, List<Host> all) {
    final c = PsColors.of(context);
    final tags = <String>{for (final h in all) ...h.tags}.toList()..sort();
    final protocols = <Protocol>{for (final h in all) h.protocol};

    Widget chip(String label, bool on, VoidCallback toggle, {IconData? icon}) =>
        Padding(
          padding: const EdgeInsets.only(right: Tk.s2),
          child: FilterChip(
            label: Text(label),
            avatar: icon == null ? null : Icon(icon, size: 15),
            selected: on,
            showCheckmark: false,
            onSelected: (_) => setState(toggle),
          ),
        );

    final search = TextField(
      key: _searchKey,
      controller: _search,
      focusNode: _searchFocus,
      onChanged: (_) => setState(() {}),
      // Enter on an address connects to it, as a browser's bar would;
      // on a name, to the first host it finds, as a launcher would.
      onSubmitted: (v) {
        if (QuickTarget.parse(v) != null) {
          _quickConnect(v.trim());
          return;
        }
        // A computer's Enter, not a phone keyboard's Done, which people
        // press to put the keyboard away.
        if (v.trim().isEmpty || !_isComputer) return;
        final first = _filtered(AppScope.of(context).hosts.hosts).firstOrNull;
        if (first != null) unawaited(_connect(first));
      },
      decoration: InputDecoration(
        hintText: context.l10n.hostsSearchHint,
        prefixIcon: Icon(Icons.search_rounded, size: 19, color: c.textFaint),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: context.l10n.commonClear,
                icon: const Icon(Icons.close_rounded, size: 16),
                onPressed: () => setState(_search.clear),
              ),
      ),
    );
    final filters = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          // A phone has one button for both, so the filters fit.
          if (MediaQuery.sizeOf(context).width >= 600)
            _SortButton(
              value: AppScope.of(context).settings.hostSort,
              onChanged: AppScope.of(context).settings.setHostSort,
            ),
          _ViewButton(
            settings: AppScope.of(context).settings,
            withSort: MediaQuery.sizeOf(context).width < 600,
          ),
          Padding(
            padding: const EdgeInsets.only(right: Tk.s2),
            child: FilterChip(
              label: Text(context.l10n.statusOnline),
              avatar: const StatusDot(
                status: Reachability.reachable,
                size: 8,
                announce: false,
              ),
              selected: _onlineOnly,
              showCheckmark: false,
              onSelected: (_) => setState(() => _onlineOnly = !_onlineOnly),
            ),
          ),
          // A phone folds the types into one menu, like Tags, so sort,
          // Online and the menus fit without scrolling sideways.
          if (protocols.length > 1 && MediaQuery.sizeOf(context).width < 600)
            _TypeButton(
              protocols: Protocol.values.where(protocols.contains).toList(),
              selected: _protocols,
              onToggle: (p) => setState(
                () => _protocols.contains(p)
                    ? _protocols.remove(p)
                    : _protocols.add(p),
              ),
            )
          else if (protocols.length > 1)
            for (final p in Protocol.values.where(protocols.contains))
              chip(
                p.label,
                _protocols.contains(p),
                () => _protocols.contains(p)
                    ? _protocols.remove(p)
                    : _protocols.add(p),
                icon: protocolIcon(p),
              ),
          if (tags.isNotEmpty)
            _TagsButton(
              tags: tags,
              selected: _tags,
              onToggle: (t) => setState(
                () => _tags.contains(t) ? _tags.remove(t) : _tags.add(t),
              ),
              onClear: () => setState(_tags.clear),
            ),
          if (_filtering)
            TextButton(
              onPressed: _clearFilters,
              child: Text(context.l10n.commonClear),
            ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // A wide window has room for the filters beside the search, which
        // gives the hosts another row.
        if (constraints.maxWidth >= 1100) {
          return Row(
            children: <Widget>[
              SizedBox(width: 360, child: search),
              const SizedBox(width: Tk.s4),
              Expanded(child: EdgeFade(child: filters)),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            search,
            const SizedBox(height: Tk.s3),
            EdgeFade(child: filters),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.hosts,
    required this.status,
    required this.probing,
    required this.wide,
    required this.onRefresh,
    required this.onAdd,
    required this.onFind,
    required this.onWake,
  });

  final List<Host> hosts;
  final Map<String, Reachability> status;
  final bool probing;
  final bool wide;
  final VoidCallback onRefresh;
  final VoidCallback onAdd;
  final VoidCallback onFind;
  final VoidCallback onWake;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final online = hosts
        .where((h) => status[h.id] == Reachability.reachable)
        .length;
    final asleep = hosts
        .where((h) => status[h.id] == Reachability.sleeping)
        .length;
    final summary = hosts.isEmpty
        ? context.l10n.hostsTagline
        : <String>[
            context.l10n.hostsCount(hosts.length),
            if (probing)
              context.l10n.hostsChecking
            else
              context.l10n.hostsOnlineCount(online),
            if (!probing && asleep > 0) context.l10n.hostsAsleepCount(asleep),
          ].join(' · ');

    // The page's own name, as every page has: Periscope's is in the
    // sidebar (or a phone's drawer), and the title bar when that's slim.
    return Row(
      children: <Widget>[
        // The menu (a phone's drawer), as on every main screen.
        const ShellMenuButton(),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l.navHosts,
                style: (wide ? t.headlineMedium : t.headlineSmall),
              ),
              const SizedBox(height: 2),
              Text(
                summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodySmall?.copyWith(color: c.textSecondary),
              ),
            ],
          ),
        ),
        // With no hosts yet, the page itself offers finding, adding and
        // importing them, and there's nothing to wake or check.
        if (hosts.isNotEmpty)
          IconButton(
            tooltip: l.wakeScreenTitle,
            onPressed: onWake,
            icon: const Icon(Icons.bolt_rounded),
          ),
        // A wide window shows each; a phone has room for Find.
        if (hosts.isEmpty)
          const SizedBox.shrink()
        else if (wide) ...<Widget>[
          IconButton(
            tooltip: l.hostsFind,
            onPressed: onFind,
            icon: const Icon(Icons.radar),
          ),
          IconButton(
            tooltip: l.hostsRecheckAll,
            onPressed: probing ? null : onRefresh,
            icon: probing
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.textSecondary,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ] else
          // A phone rechecks with a pull on the list, and imports from
          // Settings: finding hosts is the one left, in sight.
          IconButton(
            tooltip: l.hostsFind,
            onPressed: onFind,
            icon: const Icon(Icons.radar),
          ),
        const SizedBox(width: Tk.s2),
        if (wide)
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(context.l10n.hostsAdd),
          )
        else
          IconButton.filled(
            tooltip: context.l10n.hostsAdd,
            onPressed: onAdd,
            style: IconButton.styleFrom(
              backgroundColor: c.accent,
              foregroundColor: c.onAccent,
            ),
            icon: const Icon(Icons.add_rounded),
          ),
      ],
    );
  }
}

PopupMenuItem<VoidCallback> _headerItem(
  VoidCallback action,
  IconData icon,
  String label,
) => PopupMenuItem<VoidCallback>(
  value: action,
  child: Row(
    children: <Widget>[
      Icon(icon, size: 18),
      const SizedBox(width: Tk.s3),
      Text(label),
    ],
  ),
);

class _NoMatches extends StatelessWidget {
  const _NoMatches({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(context.l10n.hostsNoMatches, style: t.titleMedium),
          const SizedBox(height: Tk.s2),
          TextButton(
            onPressed: onClear,
            child: Text(context.l10n.hostsClearFilters),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.onAdd,
    required this.onFind,
    required this.onQuick,
    required this.onImport,
  });

  final VoidCallback onAdd;
  final VoidCallback onFind;
  final VoidCallback onQuick;

  /// From another app's files, or a Periscope backup.
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;

    Widget point(IconData icon, String title, String body) => Padding(
      padding: const EdgeInsets.only(bottom: Tk.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: c.accentMuted,
              borderRadius: BorderRadius.circular(Tk.radius),
            ),
            child: Icon(icon, size: 19, color: c.accent),
          ),
          const SizedBox(width: Tk.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: t.titleSmall),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: t.bodySmall?.copyWith(color: c.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(Tk.s5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const PeriscopeMark(size: 88),
              const SizedBox(height: Tk.s5),
              Text(
                context.l10n.hostsEmptyTitle,
                style: t.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Tk.s2),
              Text(
                context.l10n.hostsEmptyBody,
                textAlign: TextAlign.center,
                style: t.bodyMedium,
              ),
              const SizedBox(height: Tk.s6),
              point(
                Icons.desktop_windows_outlined,
                context.l10n.hostsPointDesktopsTitle,
                context.l10n.hostsPointDesktopsBody,
              ),
              point(
                Icons.terminal_rounded,
                context.l10n.hostsPointTerminalsTitle,
                context.l10n.hostsPointTerminalsBody,
              ),
              point(
                Icons.bolt_rounded,
                context.l10n.hostsPointWakeTitle,
                context.l10n.hostsPointWakeBody,
              ),
              const SizedBox(height: Tk.s3),
              Wrap(
                spacing: Tk.s3,
                runSpacing: Tk.s3,
                alignment: WrapAlignment.center,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: onFind,
                    icon: const Icon(Icons.radar, size: 18),
                    label: Text(context.l10n.hostsFind),
                  ),
                  OutlinedButton.icon(
                    onPressed: onAdd,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(context.l10n.hostsAdd),
                  ),
                  OutlinedButton.icon(
                    onPressed: onQuick,
                    icon: const Icon(Icons.near_me_outlined, size: 18),
                    label: Text(context.l10n.quickTitle),
                  ),
                  OutlinedButton.icon(
                    onPressed: onImport,
                    icon: const Icon(Icons.move_to_inbox_outlined, size: 18),
                    label: Text(context.l10n.hostsEmptyImport),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Connect to 198.51.100.159": offered above the results when the search text
/// is an address, so a machine can be reached without adding it first.
class _QuickConnectTile extends StatelessWidget {
  const _QuickConnectTile({required this.address, required this.onTap});

  final String address;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Material(
      color: c.accentMuted,
      borderRadius: BorderRadius.circular(Tk.radiusLg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Tk.s4),
          child: Row(
            children: <Widget>[
              Icon(Icons.near_me_rounded, color: c.accent),
              const SizedBox(width: Tk.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      context.l10n.quickConnectTo(address),
                      style: t.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      context.l10n.quickConnectToBody,
                      style: t.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_rounded, color: c.accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// The host list's order, as a compact menu at the start of the filters.
class _SortButton extends StatelessWidget {
  const _SortButton({required this.value, required this.onChanged});

  final HostSort value;
  final ValueChanged<HostSort> onChanged;

  static Map<HostSort, String> labels(AppLocalizations l) => <HostSort, String>{
    HostSort.recent: l.hostsSortRecent,
    HostSort.name: l.hostsSortName,
    HostSort.status: l.hostsSortStatus,
    HostSort.added: l.hostsSortAdded,
  };

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final labels = _SortButton.labels(l);
    return Padding(
      padding: const EdgeInsets.only(right: Tk.s2),
      child: PopupMenuButton<HostSort>(
        tooltip: l.hostsSort,
        initialValue: value,
        onSelected: onChanged,
        itemBuilder: (_) => <PopupMenuEntry<HostSort>>[
          for (final e in labels.entries)
            CheckedPopupMenuItem<HostSort>(
              value: e.key,
              checked: e.key == value,
              child: Text(e.value),
            ),
        ],
        child: Chip(
          avatar: const Icon(Icons.sort_rounded, size: 16),
          label: Text(labels[value]!),
        ),
      ),
    );
  }
}

/// How the list looks, where it's looked at: the layout, previews and
/// groups, the same settings as Settings > Appearance. Named for the layout
/// that's on, as Sort is for the order.
class _ViewButton extends StatelessWidget {
  const _ViewButton({required this.settings, this.withSort = false});

  final SettingsStore settings;

  /// On a phone: the order too, in the same menu, behind just an icon.
  final bool withSort;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final layout = settings.hostLayout;
    final icon = switch (layout) {
      HostLayout.grid => Icons.grid_view_rounded,
      HostLayout.list => Icons.view_agenda_outlined,
      HostLayout.dense => Icons.view_headline_rounded,
      HostLayout.auto => Icons.dashboard_outlined,
    };
    PopupMenuEntry<VoidCallback> choice(HostLayout v, String label) =>
        CheckedPopupMenuItem<VoidCallback>(
          value: () => settings.setHostLayout(v),
          checked: layout == v,
          child: Text(label),
        );
    final layouts = <HostLayout, String>{
      HostLayout.auto: l.commonAutomatic,
      HostLayout.grid: l.settingsGrid,
      HostLayout.list: l.settingsList,
      HostLayout.dense: l.settingsListDense,
    };
    PopupMenuEntry<VoidCallback> heading(String text) =>
        PopupMenuItem<VoidCallback>(
          enabled: false,
          height: 32,
          child: Text(text, style: sectionHeadingStyle(context)),
        );
    final sort = settings.hostSort;
    return Padding(
      padding: const EdgeInsets.only(right: Tk.s2),
      child: PopupMenuButton<VoidCallback>(
        tooltip: withSort ? l.hostsSortAndView : l.hostsView,
        onSelected: (apply) => apply(),
        itemBuilder: (_) => <PopupMenuEntry<VoidCallback>>[
          if (withSort) ...<PopupMenuEntry<VoidCallback>>[
            heading(l.hostsSort),
            for (final e in _SortButton.labels(l).entries)
              CheckedPopupMenuItem<VoidCallback>(
                value: () => settings.setHostSort(e.key),
                checked: sort == e.key,
                child: Text(e.value),
              ),
            const PopupMenuDivider(),
            heading(l.hostsView),
          ],
          choice(HostLayout.auto, l.commonAutomatic),
          choice(HostLayout.grid, l.settingsGrid),
          choice(HostLayout.list, l.settingsList),
          choice(HostLayout.dense, l.settingsListDense),
          const PopupMenuDivider(),
          CheckedPopupMenuItem<VoidCallback>(
            value: () => settings.setShowPreviews(!settings.showPreviews),
            checked: settings.showPreviews,
            // A line has no room for one.
            enabled: layout != HostLayout.dense,
            child: Text(l.settingsPreviews),
          ),
          CheckedPopupMenuItem<VoidCallback>(
            value: () => settings.setShowGroups(!settings.showGroups),
            checked: settings.showGroups,
            child: Text(l.settingsShowGroups),
          ),
        ],
        child: withSort
            ? Chip(
                label: const Icon(Icons.sort_rounded, size: 18),
                labelPadding: EdgeInsets.zero,
                padding: const EdgeInsets.symmetric(
                  horizontal: Tk.s2,
                  vertical: 6,
                ),
              )
            : Chip(avatar: Icon(icon, size: 16), label: Text(layouts[layout]!)),
      ),
    );
  }
}

/// Tag filters as one menu: a row of chips, one per tag, grows with every
/// tag someone adds and soon runs off the screen. Stays open while tags are
/// ticked, since picking several is the point.
class _TagsButton extends StatelessWidget {
  const _TagsButton({
    required this.tags,
    required this.selected,
    required this.onToggle,
    required this.onClear,
  });

  final List<String> tags;
  final Set<String> selected;
  final ValueChanged<String> onToggle;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final on = selected.where(tags.contains).toList();
    final label = switch (on.length) {
      0 => l.hostsTags,
      1 => l.hostsTagFilter(on.single),
      _ => l.hostsTagsCount(on.length),
    };
    return Padding(
      padding: const EdgeInsets.only(right: Tk.s2),
      child: MenuAnchor(
        alignmentOffset: const Offset(0, Tk.s1),
        menuChildren: <Widget>[
          for (final t in tags)
            CheckboxMenuButton(
              value: selected.contains(t),
              closeOnActivate: false,
              onChanged: (_) => onToggle(t),
              child: Text(l.hostsTagFilter(t)),
            ),
          if (on.isNotEmpty) ...<Widget>[
            const Divider(height: Tk.s2),
            MenuItemButton(
              leadingIcon: const Icon(Icons.close_rounded, size: 18),
              onPressed: onClear,
              child: Text(l.hostsClearTags),
            ),
          ],
        ],
        builder: (context, menu, _) => FilterChip(
          avatar: Icon(Icons.sell_outlined, size: 15, color: c.textSecondary),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(label),
              const SizedBox(width: 2),
              const Icon(Icons.arrow_drop_down_rounded, size: 18),
            ],
          ),
          selected: on.isNotEmpty,
          showCheckmark: false,
          tooltip: l.hostsTags,
          onSelected: (_) => menu.isOpen ? menu.close() : menu.open(),
        ),
      ),
    );
  }
}

/// One section of the host list: a group, or everything when there are no
/// groups ([name] null, and no header).
class _Section {
  const _Section(
    this.group,
    this.name,
    this.hosts,
    this.collapsed,
    this.start, {
    this.fromServer = false,
    this.shared = false,
  });

  /// The Periscope Server's computers: listed by it, not saved here.
  final bool fromServer;

  /// Hosts others shared with this person: theirs, not saved here.
  final bool shared;

  /// The group's name, or null for hosts in none.
  final String? group;

  /// What the header says; null draws no header.
  final String? name;
  final List<Host> hosts;
  final bool collapsed;

  /// The index of its first host in the whole list, for the entrance.
  final int start;
}

/// A group's heading: its name and size, folding it away on a tap.
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.name,
    required this.group,
    required this.count,
    required this.collapsed,
    required this.onToggle,
    this.onRename,
    this.onUngroup,
    this.onShare,
    this.onDrop,
    this.icon,
    this.onHelp,
    this.badge,
  });

  final String name;
  final String? group;

  /// Before the name: the Periscope Server's section has its own.
  final IconData? icon;

  /// The Periscope Server's section: helping someone from it.
  final VoidCallback? onHelp;

  /// After the count: which of the server's addresses is in use.
  final Widget? badge;

  /// A host dropped here moves into this group; null where hosts don't
  /// drag (a phone).
  final ValueChanged<Host>? onDrop;
  final int count;
  final bool collapsed;
  final VoidCallback onToggle;
  final VoidCallback? onRename;
  final VoidCallback? onUngroup;

  /// Sharing the folder on the server's web console, where hosts are mirrored.
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final motion = !MediaQuery.disableAnimationsOf(context);
    final drop = onDrop;
    final heading = _heading(context, c, t, l, motion);
    if (drop == null) return heading;
    return DragTarget<Host>(
      onWillAcceptWithDetails: (d) => d.data.group != group,
      onAcceptWithDetails: (d) => drop(d.data),
      builder: (context, candidates, _) => AnimatedContainer(
        duration: motion ? Tk.fast : Duration.zero,
        decoration: BoxDecoration(
          color: candidates.isEmpty ? Colors.transparent : c.accentMuted,
          borderRadius: BorderRadius.circular(Tk.radius),
          border: Border.all(
            color: candidates.isEmpty ? Colors.transparent : c.accent,
          ),
        ),
        child: heading,
      ),
    );
  }

  Widget _heading(
    BuildContext context,
    PsColors c,
    TextTheme t,
    AppLocalizations l,
    bool motion,
  ) {
    return Semantics(
      button: true,
      expanded: !collapsed,
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(Tk.radius),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s1, Tk.s1, 0, Tk.s1),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              children: <Widget>[
                AnimatedRotation(
                  turns: collapsed ? -0.25 : 0,
                  duration: motion ? Tk.medium : Duration.zero,
                  curve: Tk.ease,
                  child: Icon(
                    Icons.expand_more_rounded,
                    size: 20,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(width: Tk.s2),
                if (icon case final icon?) ...<Widget>[
                  Icon(icon, size: 16, color: c.textSecondary),
                  const SizedBox(width: Tk.s2),
                ],
                // Room for a long name, but never all of it: the rule after it
                // is what makes the heading read as a divider.
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.6),
                  child: Text(
                    name,
                    style: t.titleSmall,
                    overflow: TextOverflow.ellipsis,
                    semanticsLabel: collapsed
                        ? l.hostsGroupExpand(name)
                        : l.hostsGroupCollapse(name),
                  ),
                ),
                const SizedBox(width: Tk.s2),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceHigh,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '$count',
                    semanticsLabel: l.hostsGroupCount(count),
                    style: t.labelSmall?.copyWith(color: c.textSecondary),
                  ),
                ),
                if (badge != null) ...<Widget>[
                  const SizedBox(width: Tk.s2),
                  badge!,
                ],
                const SizedBox(width: Tk.s3),
                Expanded(child: Divider(color: c.border, height: 1)),
                if (onHelp != null)
                  IconButton(
                    tooltip: l.serverHelpSomeone,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.support_agent_rounded,
                      size: 18,
                      color: c.textSecondary,
                    ),
                    onPressed: onHelp,
                  ),
                if (onRename != null)
                  PopupMenuButton<VoidCallback>(
                    tooltip: l.commonMore,
                    icon: Icon(Icons.more_horiz, size: 18, color: c.textFaint),
                    onSelected: (a) => a(),
                    itemBuilder: (_) => <PopupMenuEntry<VoidCallback>>[
                      _headerItem(
                        onRename!,
                        Icons.drive_file_rename_outline_rounded,
                        l.hostsGroupRename,
                      ),
                      _headerItem(
                        onUngroup!,
                        Icons.remove_circle_outline_rounded,
                        l.hostsGroupUngroup,
                      ),
                      if (onShare != null)
                        _headerItem(
                          onShare!,
                          Icons.group_add_outlined,
                          l.hostsGroupShare,
                        ),
                    ],
                  )
                else
                  const SizedBox(width: Tk.s2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupOption extends StatelessWidget {
  const _GroupOption({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return SimpleDialogOption(
      onPressed: onTap,
      padding: const EdgeInsets.symmetric(horizontal: Tk.s5, vertical: Tk.s3),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: selected ? c.accent : c.textSecondary),
          const SizedBox(width: Tk.s4),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: selected ? c.accent : null,
                fontWeight: selected ? FontWeight.w600 : null,
              ),
            ),
          ),
          if (selected) Icon(Icons.check_rounded, size: 18, color: c.accent),
        ],
      ),
    );
  }
}

/// Asks for a group's name. Null when canceled or left empty.
Future<String?> _askGroupName(
  BuildContext context, {
  required String title,
  required String action,
  String initial = '',
}) async {
  final controller = TextEditingController(text: initial);
  final l = context.l10n;
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: l.hostsGroupName),
        onSubmitted: (v) => Navigator.of(ctx).pop(v),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(controller.text),
          child: Text(action),
        ),
      ],
    ),
  );
  controller.dispose();
  final trimmed = name?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// The protocol filters as one menu, for a phone.
class _TypeButton extends StatelessWidget {
  const _TypeButton({
    required this.protocols,
    required this.selected,
    required this.onToggle,
  });

  final List<Protocol> protocols;
  final Set<Protocol> selected;
  final ValueChanged<Protocol> onToggle;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final on = protocols.where(selected.contains).toList();
    final label = switch (on.length) {
      0 => l.hostsType,
      1 => on.single.label,
      _ => on.map((p) => p.label).join(', '),
    };
    return Padding(
      padding: const EdgeInsets.only(right: Tk.s2),
      child: MenuAnchor(
        alignmentOffset: const Offset(0, Tk.s1),
        menuChildren: <Widget>[
          for (final p in protocols)
            CheckboxMenuButton(
              value: selected.contains(p),
              closeOnActivate: false,
              onChanged: (_) => onToggle(p),
              trailingIcon: Icon(protocolIcon(p), size: 18),
              child: Text(p.label),
            ),
        ],
        builder: (context, menu, _) => FilterChip(
          avatar: Icon(
            on.length == 1 ? protocolIcon(on.single) : Icons.category_outlined,
            size: 15,
            color: c.textSecondary,
          ),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(label),
              const SizedBox(width: 2),
              const Icon(Icons.arrow_drop_down_rounded, size: 18),
            ],
          ),
          selected: on.isNotEmpty,
          showCheckmark: false,
          tooltip: l.hostsType,
          onSelected: (_) => menu.isOpen ? menu.close() : menu.open(),
        ),
      ),
    );
  }
}
