import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../server/manage/run_command_sheet.dart';
import '../../server/server_settings.dart' show showServerSignIn;
import '../../server/help_someone.dart';
import '../../server/manage/computer_bulk.dart';
import '../../server/manage/manage_common.dart';
import '../../server/manage/computer_screen.dart';
import '../../server/manage/share_folder.dart';
import '../../server/same_computer.dart';
import '../../server/server_banner.dart';
import '../../server/periscope_server.dart';
import '../../files/files_host.dart';
import '../os_detection.dart';
import '../../../app/app_commands.dart';
import '../../../app/app_scope.dart';
import '../../../core/widgets/route_front.dart';
import '../../../core/widgets/edge_fade.dart';
import '../../../core/widgets/settings_widgets.dart' show sectionHeadingStyle;
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/page_parts.dart';
import '../data/reachability_probe.dart';
import '../data/host_query.dart';
import '../data/host_sort.dart';
import '../../server/manage/first_computer.dart';
import '../data/tags.dart';
import '../data/owner_line.dart';
import '../../command/command_bar.dart';
import '../../command/command_query.dart';
import '../model/host.dart';
import '../../discovery/discovery_screen.dart';
import '../../sessions/session_manager.dart';
import '../../tunnels/tunnels_screen.dart';
import '../../wake/wake_dialog.dart';
import '../../wake/wake_job.dart';
import '../../wake/mac_finder.dart';
import '../../wake/mac_learning.dart';
import '../../wake/wake_screen.dart';
import '../../wake/wake_setup.dart';
import 'host_delete.dart';
import 'host_editor.dart';
import '../../power/power_sheet.dart';
import '../../power/power.dart' show PowerAction;
import '../../power/restart_wait.dart';
import '../../../core/settings/settings_store.dart';
import '../../../core/widgets/periscope_mark.dart';
import 'host_card.dart';
import 'status_dot.dart';
import '../../../l10n/l10n.dart';
import 'quick_connect.dart';
import '../../shortcuts/launcher_shortcuts.dart';
import '../../backup/backup_settings.dart';
import '../../backup/shared_hosts.dart';
import '../../import/import_flow.dart';
import '../../../core/widgets/adaptive.dart';
import '../model/same_machine.dart';
import '../../../core/widgets/pill_choice.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/spinner.dart';
import '../../../core/widgets/dialog_motion.dart';

class HostsScreen extends StatefulWidget {
  const HostsScreen({this.onShowDeploy, super.key});

  /// Deploy, for an admin's first page (Many Computers).
  final VoidCallback? onShowDeploy;

  @override
  State<HostsScreen> createState() => _HostsScreenState();
}

class _HostsScreenState extends State<HostsScreen> with WidgetsBindingObserver {
  final Map<String, Reachability> _status = <String, Reachability>{};
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  /// Keeps the search field (and its focus) when a wider window moves it
  /// beside the filters.
  final GlobalKey _searchKey = GlobalKey();
  StreamSubscription<AppCommand>? _commands;
  bool _probing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The server's computers, kept fresh while the list is up.
      _server = AppScope.of(context).server?..watch();
      if (AppScope.of(context).settings.probeOnLaunch) unawaited(_refresh());
      // A shortcut or the tile may have started the app.
      _onHostRequests();
    });
    // Saved hosts checked again each minute while the list is in sight, as
    // the web console's are: a dot from this morning isn't a status.
    WidgetsBinding.instance.addObserver(this);
    _recheckEvery = Timer.periodic(recheckEvery, (_) => _recheck());
    HostRequests.instance.addListener(_onHostRequests);
    commandComputers = _commandEntries;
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

  /// How often saved hosts are checked while the list is in sight (the web
  /// console's minute).
  static const Duration recheckEvery = Duration(minutes: 1);
  Timer? _recheckEvery;

  /// When the hosts were last checked, by anything.
  DateTime? _checkedAt;

  /// What the checks have learned, for the minute's rechecks.
  final ProbeMemory _memory = ProbeMemory();
  bool _inFront = true;

  /// Whether this page is the one showing (not a place behind another).
  bool _shown = true;

  /// Checks the saved hosts again, when that's wanted (Settings > Check
  /// Hosts Automatically) and somebody can see the answer: the app in
  /// front, this page showing with nothing over it, no check under way,
  /// and the last one at least [after] ago.
  void _recheck({Duration after = Duration.zero}) {
    if (!mounted || !_inFront || !_shown || _probing) return;
    if (!AppScope.of(context).settings.probeOnLaunch) return;
    if (!routeInFront(context)) return;
    final last = _checkedAt;
    if (last != null && clock.now().difference(last) < after) return;
    unawaited(_refresh(server: false));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Inactive is still in sight (a desktop window that lost focus, a
    // phone's call banner); hidden and paused are not.
    final front = switch (state) {
      AppLifecycleState.resumed || AppLifecycleState.inactive => true,
      _ => false,
    };
    if (front == _inFront) return;
    _inFront = front;
    // Back from somewhere else: what the dots say is from before.
    if (front) _recheck(after: const Duration(seconds: 15));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Hidden places have their tickers off (FadeIndexedStack).
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown == _shown) return;
    _shown = shown;
    if (shown) _recheck(after: recheckEvery);
  }

  /// Everything listed, as last built: what the command bar finds.
  List<Host> _everything = const <Host>[];

  /// The server's computers already seen (null until its list is in), and
  /// those that joined since, lit once on their cards.
  Set<String>? _seenComputers;
  final Set<String> _joined = <String>{};

  /// Whose list [_seenComputers] is: another server or account starts it
  /// again, rather than lighting every computer as new.
  String? _seenFor;

  void _noteJoined(PeriscopeServer? server, List<Host> computers) {
    final whose = server == null
        ? null
        : '${server.url}|${server.settings.serverUsername}';
    if (whose != _seenFor) {
      _seenFor = whose;
      _seenComputers = null;
    }
    if (server == null || !server.loaded) return;
    final ids = <String>{for (final h in computers) h.id};
    final seen = _seenComputers;
    _seenComputers = ids;
    if (seen == null) return;
    final fresh = ids.difference(seen);
    if (fresh.isEmpty) return;
    _joined.addAll(fresh);
    Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _joined.removeAll(fresh));
    });
  }

  /// The command bar's computers for [query] (see matchCommand): what can
  /// be done to each, as its card and menu can; recently used ones with
  /// nothing typed; and an address to connect to as typed.
  List<CommandEntry> _commandEntries(BuildContext context, String query) {
    final l = context.l10n;
    final targets = <String, Host>{};
    final list = <CommandTarget>[
      for (final h in _everything)
        if (targets.putIfAbsent(h.id, () => h) == h) _commandTarget(context, h),
    ];
    String subtitle(Host h) => h.fromServer
        ? (h.os?.name ?? h.address)
        : (h.username == null || h.username!.isEmpty
              ? h.endpoint
              : '${h.username}@${h.endpoint}');
    if (query.trim().isEmpty) {
      final recent = list.where((t) => t.lastUsed > 0 && t.canConnect).toList()
        ..sort((a, b) => b.lastUsed.compareTo(a.lastUsed));
      return <CommandEntry>[
        for (final t in recent.take(5))
          CommandEntry(
            icon: protocolIcon(targets[t.id]!.protocol),
            glyph: _kindGlyph(targets[t.id]!.protocol),
            title: t.name,
            subtitle: subtitle(targets[t.id]!),
            section: l.commandBarRecent,
            run: () => unawaited(_connect(targets[t.id]!)),
          ),
      ];
    }
    final matches = matchCommand(query, list).take(8).toList();
    // A saved one's own name or address: that one, not Quick Connect.
    final exact = matches.any(
      (m) =>
          foldCommand(m.target.name) == foldCommand(query.trim()) ||
          foldCommand(m.target.address) == foldCommand(query.trim()),
    );
    return <CommandEntry>[
      // An address, as typed: Quick Connect, first unless a name says it.
      if (looksLikeAddress(query) && !exact)
        CommandEntry(
          icon: PsIcons.navigationArrow,
          title: l.commandConnect(query.trim()),
          section: l.commandBarComputers,
          run: () => unawaited(_quickConnect(query.trim())),
        ),
      for (final m in matches)
        CommandEntry(
          glyph: m.verb == CommandVerb.connect
              ? _kindGlyph(targets[m.target.id]!.protocol)
              : null,
          icon: switch (m.verb) {
            CommandVerb.connect => protocolIcon(targets[m.target.id]!.protocol),
            CommandVerb.wake => PsIcons.lightning,
            CommandVerb.files => PsIcons.folderOpen,
            CommandVerb.page => PsIcons.identificationCard,
            CommandVerb.share => PsIcons.shareNetwork,
          },
          title: switch (m.verb) {
            CommandVerb.connect => m.target.name,
            CommandVerb.wake => l.commandWake(m.target.name),
            CommandVerb.files => l.commandFiles(m.target.name),
            CommandVerb.page => l.commandPage(m.target.name),
            CommandVerb.share => l.commandShare(m.target.name),
          },
          subtitle: subtitle(targets[m.target.id]!),
          section: l.commandBarComputers,
          run: () {
            final h = targets[m.target.id]!;
            unawaited(switch (m.verb) {
              CommandVerb.connect => _connect(h),
              CommandVerb.wake => _act(h, HostAction.wake),
              CommandVerb.files when h.fromServer => _openComputerFiles(h),
              CommandVerb.files => _act(h, HostAction.files),
              CommandVerb.page => _act(h, HostAction.computerPage),
              CommandVerb.share => _act(h, HostAction.share),
            });
          },
        ),
    ];
  }

  /// An agent computer's mark in the command bar (the other kinds are
  /// font glyphs).
  static Widget Function(double, Color)? _kindGlyph(Protocol p) =>
      p == Protocol.agent
      ? (size, color) => kindIcon(p, size: size, color: color)
      : null;

  /// What the command bar may do to [h] now, as its card and menu may.
  CommandTarget _commandTarget(BuildContext context, Host h) {
    final d = _device(h);
    final status = _status[h.id] ?? Reachability.unknown;
    final manage = d?.manage ?? false;
    return CommandTarget(
      id: h.id,
      name: h.label,
      address: h.fromServer
          ? ''
          : (h.username == null || h.username!.isEmpty
                ? h.endpoint
                : '${h.username}@${h.endpoint}'),
      tags: h.tags,
      group: h.group ?? '',
      // A computer that's off, and that nobody here can wake, has only its
      // page; anything else connects (waking first, asleep).
      canConnect:
          !h.fromServer ||
          status == Reachability.reachable ||
          (status == Reachability.sleeping && manage),
      // A host someone shared isn't woken from here (its MAC is the
      // owner's), as its menu.
      canWake: h.fromServer
          ? status == Reachability.sleeping && manage
          : !h.sharedWithMe && h.canWake && status != Reachability.reachable,
      // A saved host's files come over SSH; a computer's as its page has
      // them.
      canFiles: !h.fromServer || (d?.files ?? false),
      hasPage: h.fromServer,
      canShare: h.fromServer
          ? manage && !(d?.temporary ?? true)
          : canShareHost(context, h),
      // Here, or (a server's computer) from anywhere, the web console too.
      lastUsed: math.max(
        (h.lastConnected?.millisecondsSinceEpoch ?? 0) ~/ 1000,
        d?.lastUsed ?? 0,
      ),
    );
  }

  @override
  void dispose() {
    _server?.unwatch();
    _recheckEvery?.cancel();
    for (final w in _restartWatches) {
      w.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    if (commandComputers == _commandEntries) commandComputers = null;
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
        ScaffoldMessenger.of(context)
            .toast(context.l10n.shortcutHostGone, error: true);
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
          .toast(context.l10n.linkUnreadable, error: true);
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

  /// Checks every saved host (and, unless it's the minute's own check, asks
  /// the server for its computers, which it also keeps fresh by itself).
  Future<void> _refresh({bool server = true}) async {
    final scope = AppScope.of(context);
    if (server) unawaited(scope.server?.refresh());
    final shared = <Host>[for (final s in _sharedHere()) s.host];
    if (scope.hosts.hosts.isEmpty && shared.isEmpty) return;
    if (_probing) return;
    // From package:clock, which a test can move.
    _checkedAt = clock.now();
    setState(() => _probing = true);
    // The minute's own check rechecks what's known the gentle way (pings
    // where ping works, a knock only when that can't tell: ProbeMemory),
    // as the server's are; launch, pull to refresh and Recheck All check
    // each host fully.
    final results = await scope.probe.probeAll(
      scope.hosts.hosts,
      memory: _memory,
      recheck: !server,
    );
    final theirs = await scope.probe.probeAll(
      shared,
      memory: _memory,
      recheck: !server,
    );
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
      messenger.toast(l.wakeLearnedMac(learned.label));
    }
  }

  /// A saved host, or one of the server's computers.
  Future<void> _wakeAny(Host host) =>
      host.fromServer ? _wakeServer(host) : _wake(host);

  /// Wakes a saved host, in the waking dialog: once it's up, Connect; if it's
  /// closed before then, the card goes on watching (see [_watchWake]).
  Future<void> _wake(Host host) async {
    if (!await confirmWake(context, host.label, thenConnect: false)) return;
    if (!mounted) return;
    final outcome = await showWake(context, () => HostWakeJob(context, host));
    if (mounted) await _afterWake(host, outcome);
  }

  /// What a closed waking dialog leaves to do: connect, show it's up, or
  /// keep watching for it.
  Future<void> _afterWake(Host host, WakeOutcome outcome) async {
    switch (outcome) {
      case WakeOutcome.connect:
      case WakeOutcome.awake:
        setState(() => _status[host.id] = Reachability.reachable);
        if (outcome == WakeOutcome.connect) await _connect(host);
      case WakeOutcome.waiting:
        unawaited(_watchWake(host));
      case WakeOutcome.closed:
        break;
    }
  }

  /// Hosts woken and not yet answering: their cards say so.
  final Set<String> _waking = <String>{};

  /// After a wake whose dialog was closed early, checks on [host] every
  /// couple of seconds until it answers (then says so, with Connect) or a
  /// minute and a half goes by (then says it hasn't, with Wake Again): so
  /// it's never a guess whether the wake worked. A server's computer is up
  /// once the server lists it online.
  Future<void> _watchWake(Host host) async {
    if (!_waking.add(host.id)) return;
    setState(() {});
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    var state = Reachability.unknown;
    final until = clock.now().add(const Duration(seconds: 90));
    while (mounted && clock.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      final server = scope.server;
      if (host.fromServer && server != null) {
        await server.refresh();
        state = server.statusOf(host);
      } else {
        // Its port: a ping's reply comes long before it listens.
        state = await scope.probe.port(host);
      }
      if (!mounted) return;
      setState(() => _status[host.id] = state);
      if (state == Reachability.reachable) break;
    }
    if (!mounted) return;
    setState(() => _waking.remove(host.id));
    messenger.hideCurrentSnackBar();
    messenger.showPsSnackBar(
      state == Reachability.reachable
          ? toastBar(
              messenger.context,
              l.hostsAwake(host.label),
              action: SnackBarAction(
                label: l.commonConnect,
                onPressed: () => _connect(host),
              ),
            )
          : toastBar(
              messenger.context,
              l.hostsNotAwake(host.label),
              error: true,
              duration: const Duration(seconds: 10),
              action: SnackBarAction(
                label: l.hostsWakeAgain,
                onPressed: () => _wakeAny(host),
              ),
            ),
    );
  }

  /// After a bulk Wake: the server's computers it went for ([ids]) say
  /// Waking on their cards until they're online, and one notice says how it
  /// ended (all awake, or which haven't answered, with Wake Again), as the
  /// web console's. One alone is watched as a single wake is.
  Future<void> _watchWakeMany(List<int> ids) async {
    final scope = AppScope.of(context);
    final server = scope.server;
    if (server == null) return;
    final ids0 = ids.map((id) => '${PeriscopeServer.hostPrefix}$id').toSet();
    final hosts = server.hosts.where((h) => ids0.contains(h.id)).toList();
    if (hosts.isEmpty) return;
    if (hosts.length == 1) return _watchWake(hosts.single);
    final mine = hosts.where((h) => _waking.add(h.id)).toList();
    if (mine.isEmpty) return;
    setState(() {});
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final up = <String>{};
    final until = clock.now().add(const Duration(seconds: 90));
    while (mounted && clock.now().isBefore(until) && up.length < mine.length) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      await server.refresh();
      if (!mounted) return;
      setState(() {
        for (final h in mine) {
          final state = server.statusOf(h);
          _status[h.id] = state;
          if (state == Reachability.reachable) up.add(h.id);
        }
      });
    }
    if (!mounted) return;
    setState(() => _waking.removeAll(mine.map((h) => h.id)));
    final late = mine.where((h) => !up.contains(h.id)).toList();
    messenger.hideCurrentSnackBar();
    messenger.showPsSnackBar(
      late.isEmpty
          ? toastBar(messenger.context, l.bulkWakeAwake(mine.length))
          : toastBar(
              messenger.context,
              l.bulkWakeLate(
                andList(late.map((h) => h.label).toList()),
                late.length,
              ),
              error: true,
              duration: const Duration(seconds: 10),
              action: SnackBarAction(
                label: l.hostsWakeAgain,
                onPressed: () => unawaited(
                  runBulk(
                    context,
                    server,
                    <int>[
                      for (final h in late)
                        int.parse(
                          h.id.substring(PeriscopeServer.hostPrefix.length),
                        ),
                    ],
                    'wake',
                    wentFor: (ids) => unawaited(_watchWakeMany(ids)),
                  ),
                ),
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

    if (!await confirmWake(context, host.label, thenConnect: true)) {
      return false;
    }
    if (!mounted) return false;
    final go = await wakeAndWaitFor(context, host);
    if (!mounted) return false;
    if (go) unawaited(_refreshOne(host));
    return go;
  }

  void _openWake() => unawaited(
    showWakeScreen(
      context,
      // A server's computer is woken by the server, as from its card.
      onWake: (h) => h.fromServer ? _wakeAny(h) : _wake(h),
      onSetUp: (host) => _act(host, HostAction.setUpWake),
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
          .toast(context.l10n.hostsNeedsUsername, error: true);
      return;
    }

    if (host.fromServer) {
      // As the web console's card: asleep, woken first (by someone who
      // manages it); off, or not theirs to wake, its page.
      if (_status[host.id] != Reachability.reachable) {
        final d = _device(host);
        if (d != null && d.canWake && d.manage) {
          await _wakeServer(host, connect: true);
        } else {
          await _act(host, HostAction.computerPage);
        }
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

  /// Restarts being watched from here, stopped with the page.
  final _restartWatches = <RestartWatch>{};

  /// Restarted from its card: "{host} is back." with Connect once it's
  /// up again, or that it hasn't come back (restart_wait.dart).
  void _watchRestart(PeriscopeServer server, int id, Host host) {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final watch = RestartWatch(server, id);
    _restartWatches.add(watch);
    void moved() {
      if (!watch.back && !watch.late) return;
      // Disposed after this round of listeners, never inside it.
      watch
        ..removeListener(moved)
        ..stop();
      _restartWatches.remove(watch);
      scheduleMicrotask(watch.dispose);
      if (!mounted) return;
      unawaited(server.refresh());
      messenger.hideCurrentSnackBar();
      messenger.showPsSnackBar(
        watch.back
            ? toastBar(
                context,
                l.restartBack(host.label),
                action: SnackBarAction(
                  label: l.commonConnect,
                  onPressed: () => AppScope.of(context).sessions.open(host, SessionKind.desktop),
                ),
              )
            : toastBar(
                context,
                l.restartLate(host.label),
                error: true,
                duration: const Duration(seconds: 10),
              ),
      );
    }

    watch.addListener(moved);
  }

  /// Wakes one of the server's computers, as a saved host is woken: asked
  /// first if that's on, then the waking dialog until its agent is back
  /// online (see [ServerWakeJob]), then the same watch if it's closed early.
  /// [connect]: tapped while asleep, so it connects once it's up.
  Future<void> _wakeServer(Host host, {bool connect = false}) async {
    final id = int.tryParse(
      host.id.substring(PeriscopeServer.hostPrefix.length),
    );
    if (AppScope.of(context).server == null || id == null) return;
    if (!await confirmWake(context, host.label, thenConnect: connect)) return;
    if (!mounted) return;
    final outcome = await showWake(
      context,
      () => ServerWakeJob.of(context, id, host.label),
      connecting: connect,
    );
    if (mounted) await _afterWake(host, outcome);
  }

  /// A server computer's files, as its page opens them.
  Future<void> _openComputerFiles(Host host) async {
    AppScope.of(context).sessions.open(host, SessionKind.files);
  }

  Future<void> _openFiles(Host host) async {
    if (!await _ensureAwake(host) || !mounted) return;
    final scope = AppScope.of(context);
    // A server's computer: its files come over a session with it, opened
    // on them, as Files does.
    if (host.fromServer) {
      scope.sessions.open(host, SessionKind.desktop, filesFirst: true);
      return;
    }
    final key = await trustedKeys();
    if (!mounted) return;
    scope.sessions.open(
      filesHostFor(scope.hosts.hosts, host, key: key),
      SessionKind.files,
    );
  }

  /// Which filters are on. Status, kind and tags combine with each other
  /// and with the search text, as the web console's.
  _Show _show = _Show.all;
  final Set<Protocol> _protocols = <Protocol>{};

  /// The server's computers picked to act on together, by id.
  final Set<int> _picked = <int>{};

  /// This device's own hosts picked, by id.
  final Set<String> _pickedHosts = <String>{};

  /// The sections as last drawn: Select All takes what isn't folded away.
  List<_Section> _drawn = const <_Section>[];

  /// Picking, of anything still there and shown (a picked host deleted, or
  /// hidden by a filter, doesn't hold the bar open at "0 selected").
  bool get _selecting {
    final scope = AppScope.of(context);
    final server = scope.server;
    if (server != null &&
        _filtered(server.hosts).any((h) => _picked.contains(_device(h)?.id))) {
      return true;
    }
    return _filtered(scope.hosts.hosts).any((h) => _pickedHosts.contains(h.id));
  }

  bool get _filtering =>
      _search.text.trim().isNotEmpty ||
      _show != _Show.all ||
      _protocols.isNotEmpty;

  /// The server's computers by host id, built once a build rather than
  /// looked up again for every host each time it's filtered.
  Map<String, ServerDevice> _devices = const <String, ServerDevice>{};

  ServerDevice? _device(Host h) => h.fromServer ? _devices[h.id] : null;

  /// [h]'s status in the words the filters and search use: online, in-use,
  /// asleep, offline, or unknown while it's checked.
  String _statusWord(Host h) {
    final d = _device(h);
    if (d != null && d.online && d.viewer != null) return 'in-use';
    return switch (_status[h.id]) {
      Reachability.reachable => 'online',
      Reachability.sleeping => 'asleep',
      Reachability.unreachable => 'offline',
      Reachability.unknown || Reachability.untold || null => 'unknown',
    };
  }

  /// Whether a machine in [status] shows under the Status choice: one still
  /// being checked shows until its answer comes, rather than vanishing.
  bool _shows(String status) => switch (_show) {
    _Show.all => true,
    _ when status == 'unknown' => _show != _Show.inUse,
    _Show.online => status == 'online' || status == 'in-use',
    _Show.inUse => status == 'in-use',
    _Show.asleep => status == 'asleep',
    _Show.offline => status == 'offline',
  };

  /// What [h] offers the search, as the web console's filter does.
  SearchTarget _target(Host h) {
    final scope = AppScope.of(context);
    final d = _device(h);
    return SearchTarget(
      name: h.label,
      status: _statusWord(h),
      group: d?.group ?? h.group ?? '',
      owner: d?.owner ?? scope.shared?.ownerOf(h.id) ?? '',
      tags: h.tags,
      os: '${h.os?.id ?? ''} ${h.os?.name ?? ''}',
      text: <String>[
        if (!h.fromServer) ...<String>[
          h.address,
          '${h.address}:${h.port}',
          ?h.username,
        ],
        ?h.notes,
        h.protocol.label,
      ],
      mine: d?.mine ?? !h.sharedWithMe,
      help: d?.temporary ?? false,
      agent: d?.agent,
      agentVersion: d?.agentVersion,
    );
  }

  List<Host> _filtered(List<Host> hosts) {
    final q = _search.text.trim().toLowerCase();
    final sort = AppScope.of(context).settings.hostSort;
    final added = <String, int>{
      for (var i = 0; i < hosts.length; i++) hosts[i].id: i,
    };
    int rank(Host h) => switch (_status[h.id]) {
      Reachability.reachable => 0,
      Reachability.sleeping => 1,
      Reachability.unknown || Reachability.untold || null => 2,
      Reachability.unreachable => 3,
    };
    // A server's computer: on now is most recent, then when it was last
    // seen, as the web console sorts it (host_sort.dart).
    int? recent(Host h) => switch (_device(h)) {
      final d? when d.online => 9999999999,
      final d? =>
        d.lastSeen == null ? null : d.lastSeen!.millisecondsSinceEpoch ~/ 1000,
      null => switch (h.lastConnected) {
        final at? => at.millisecondsSinceEpoch ~/ 1000,
        null => null,
      },
    };
    SortKey key(Host h) => SortKey(
      name: h.label,
      favorite: h.favorite,
      recent: recent(h),
      rank: rank(h),
      added: added[h.id]!,
    );
    int compare(Host a, Host b) => compareMachines(key(a), key(b), sort);

    final query = HostQuery.parse(q);
    return hosts.where((h) {
      if (!_shows(_statusWord(h))) return false;
      if (_protocols.isNotEmpty && !_protocols.contains(h.protocol)) {
        return false;
      }
      return query.isEmpty || query.matches(_target(h));
    }).toList()..sort(compare);
  }

  /// The list in sections by group, once any host has one. A search shows
  /// its matches together instead: they are what is being looked for.
  /// Help sessions first, then your groups (a saved host's and a server
  /// computer's of the same name are one), then what others shared with
  /// you, as the web console lists them.
  List<_Section> _sections(
    List<Host> hosts,
    Set<String> collapsed,
    List<Host> help,
    List<Host> shared, {
    List<Host> others = const <Host>[],
  }) {
    final more = <_Section>[];
    if (help.isNotEmpty) {
      final name = tr.hostsHelpSessions;
      more.add(
        _Section(null, name, help, collapsed.contains(name), help: true),
      );
    }
    final saved = _savedSections(hosts, collapsed);
    // An admin sees others' computers too: each person's under their name.
    final owners = <String>{
      for (final h in others) _device(h)?.owner ?? '',
    }.toList()..sort();
    for (final owner in owners) {
      final list = others.where((h) => _device(h)?.owner == owner).toList();
      final name = tr.hostsOwnersComputers(owner);
      more.add(
        _Section(null, name, list, collapsed.contains(name), others: true),
      );
    }
    // Others' hosts last, in their own section, by who shared them.
    if (shared.isNotEmpty) {
      final name = tr.hostsSharedWithYou;
      more.add(
        _Section(null, name, shared, collapsed.contains(name), shared: true),
      );
    }
    if (more.isEmpty) return saved;
    return <_Section>[
      ...more.where((s) => s.help),
      ...saved.where((s) => s.hosts.isNotEmpty),
      ...more.where((s) => !s.help && !s.shared),
      ...more.where((s) => s.shared),
    ];
  }

  /// Every group: this device's, then the server computers' that it hasn't.
  List<String> _allGroups() {
    final scope = AppScope.of(context);
    final local = scope.hosts.allGroups;
    final server = <String>{
      for (final d in scope.server?.devices ?? const <ServerDevice>[])
        if (d.mine && !d.temporary && d.group.isNotEmpty) d.group,
    }.where((g) => !local.contains(g)).toList()..sort();
    return <String>[...local, ...server];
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
    final groups = _allGroups();
    final scope = AppScope.of(context);
    // This device's hosts in no group, kept in step with the web console:
    // said so, so nobody wonders why the web console has them too.
    final syncOn = scope.settings.syncWeb && (scope.server?.signedIn ?? false);
    bool mirrored(Host h) =>
        _ownHost(h) && (scope.shared?.isMirrored(h.id) ?? false);
    final ungrouped = hosts.where((h) => h.group == null && _ownHost(h));
    // Named Synced Hosts only when every one of them is; the note (and the
    // mark on each) where any is, as some can be kept off the web console.
    final note = syncOn && ungrouped.any(mirrored)
        ? tr.hostsSyncedBodyApp(_serverName())
        : null;
    final loose = note != null && ungrouped.every(mirrored)
        ? tr.hostsSynced
        : tr.hostsUngrouped;
    // Kept while searching, as the web console keeps them: where a match
    // sits is part of what it is.
    if (groups.isEmpty || !scope.settings.showGroups) {
      if (note != null && scope.settings.showGroups) {
        return <_Section>[
          _Section(null, loose, hosts, collapsed.contains(loose), note: note),
        ];
      }
      return <_Section>[_Section(null, null, hosts, false)];
    }
    final out = <_Section>[];
    void add(String? group, String name, List<Host> list, [String? note]) {
      if (list.isEmpty) return;
      out.add(
        _Section(group, name, list, collapsed.contains(name), note: note),
      );
    }

    for (final g in groups) {
      add(g, g, hosts.where((h) => h.group == g).toList());
    }
    add(null, loose, hosts.where((h) => h.group == null).toList(), note);
    return out;
  }

  /// The server this device keeps its hosts in step with, as its address.
  String _serverName() {
    final url = AppScope.of(context).settings.serverUrl ?? '';
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isEmpty ? url : host;
  }

  Future<void> _renameGroup(String group) async {
    final name = await _askGroupName(
      context,
      title: context.l10n.hostsGroupRenameTitle(group),
      initial: group,
      action: context.l10n.commonRename,
    );
    if (name == null || name == group || !mounted) return;
    final scope = AppScope.of(context);
    final settings = scope.settings;
    final wasCollapsed = settings.collapsedGroups.contains(group);
    if (scope.hosts.allGroups.contains(group)) {
      await scope.hosts.renameGroup(group, name);
    }
    // The server's computers in it move with it.
    final server = scope.server;
    final ids = <int>[
      for (final d in server?.devices ?? const <ServerDevice>[])
        if (d.mine && !d.temporary && d.group == group) d.id,
    ];
    if (ids.isNotEmpty && server != null && mounted) {
      await runBulk(context, server, ids, 'move', group: name);
      unawaited(server.refresh());
    }
    if (wasCollapsed) {
      await settings.setGroupCollapsed(group, false);
      await settings.setGroupCollapsed(name, true);
    }
  }

  Future<void> _moveToGroup(Host host) async {
    final l = context.l10n;
    final d = AppScope.of(context).server?.deviceFor(host);
    if (d != null) {
      await _moveMany(
        l.hostMoveToGroupTitle(host.label),
        <int>[d.id],
        const <Host>[],
        current: d.group,
        hasCurrent: true,
      );
      return;
    }
    await _moveMany(
      l.hostMoveToGroupTitle(host.label),
      const <int>[],
      <Host>[host],
      current: host.group,
      hasCurrent: true,
    );
  }

  /// A group to move things to, as the web console asks it: each group one
  /// tap, No Group where everything moved can be in none ([allowNone]: a
  /// server's computer is always in one), and a new one named. [current]
  /// (with [hasCurrent]) is ticked. Null when it's left; else the group
  /// (null in it for none).
  Future<(String?,)?> _pickGroup(
    String title, {
    String? current,
    bool hasCurrent = false,
    required bool allowNone,
  }) async {
    final l = context.l10n;
    final choice = await showPsDialog<(bool, String?)>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: DialogTitle(title),
        children: <Widget>[
          for (final g in _allGroups())
            _GroupOption(
              icon: PsIcons.squaresFour,
              label: g,
              selected: hasCurrent && current == g,
              onTap: () => Navigator.of(ctx).pop((true, g)),
            ),
          if (allowNone)
            _GroupOption(
              icon: PsIcons.selectionSlash,
              label: l.hostNoGroup,
              selected: hasCurrent && current == null,
              onTap: () => Navigator.of(ctx).pop((true, null)),
            ),
          const Divider(),
          _GroupOption(
            icon: PsIcons.plus,
            label: l.hostNewGroup,
            selected: false,
            onTap: () => Navigator.of(ctx).pop((false, null)),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return null;
    var (picked, group) = choice;
    if (!picked) {
      group = await _askGroupName(
        context,
        title: l.hostNewGroup,
        action: l.commonMove,
      );
      if (group == null || !mounted) return null;
    }
    return (group,);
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
    bool sameHeight = true,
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
          crossAxisAlignment: sameHeight
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.start,
          children: <Widget>[
            side(0, widths.$1),
            const SizedBox(width: Tk.s4),
            side(1, widths.$2),
          ],
        );
        // Compact lines just sit side by side, tops aligned: one measures
        // its width (a LayoutBuilder), which IntrinsicHeight can't ask.
        if (!sameHeight) return row;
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
            boxShadow: Tk.shadow(context, Elevation.md),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(PsIcons.dotsSixVertical, size: 16, color: c.textFaint),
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
    _show = _Show.all;
    _protocols.clear();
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
    final choice = await showChooser<int>(
      context,
      title: l.importTitle,
      options: <ChooserOption<int>>[
        ChooserOption<int>(
          icon: PsIcons.trayArrowDown,
          title: l.importFiles,
          body: l.importFilesBody,
          value: 0,
        ),
        ChooserOption<int>(
          icon: PsIcons.boxArrowUp,
          title: l.backupRestore,
          body: l.backupRestoreBody,
          value: 1,
        ),
      ],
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

  /// Chose to use the app without a server, for now: the welcome steps aside
  /// for Add's choices.
  bool _noServer = false;

  /// An admin's new, empty server: the first page is adding this computer
  /// (FirstComputer), as the web console's, until something's added or it's
  /// set aside. Decided once the server's list is in.
  bool? _firstRun;
  bool _firstJoined = false;
  bool _firstAsking = false;
  GlobalKey<FirstComputerState> _firstKey = GlobalKey<FirstComputerState>();

  /// The account [_firstRun] was decided for: signing out, or into another
  /// account or server, decides it again, with a page of its own.
  String? _firstFor;

  /// Whether the first page stays: [nothing] listed yet, or the computer
  /// that came in is the one it waits on (shown as in, with Connect).
  bool _showFirst(PeriscopeServer? server, bool nothing, bool savedAny) {
    final account = server == null || !server.signedIn
        ? null
        : '${server.url}|${server.username}';
    if (account != _firstFor) {
      _firstFor = account;
      _firstRun = null;
      _firstJoined = false;
      _firstAsking = false;
      _firstKey = GlobalKey<FirstComputerState>();
    }
    if (server == null || !server.signedIn) return false;
    if (_firstRun == null &&
        server.loaded &&
        server.error == null &&
        server.role != null) {
      _firstRun = server.role == 'admin' && nothing;
    }
    if (_firstRun != true) return false;
    if (nothing || _firstJoined || _firstAsking) return true;
    // A saved host: it gives way.
    if (savedAny) {
      _firstRun = false;
      return false;
    }
    // A computer came in: the one it waits on, or another?
    _firstAsking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final mine = await _firstKey.currentState?.check() ?? false;
      if (!mounted) return;
      setState(() {
        _firstAsking = false;
        if (mine) {
          _firstJoined = true;
        } else {
          _firstRun = false;
        }
      });
    });
    return true;
  }

  /// Shares [group] of this device's hosts, and says so on its heading.
  Future<void> _shareGroup(PeriscopeServer server, String group) async {
    final shared = AppScope.of(context).shared;
    final now = await showShareFolder(context, server, group);
    if (now != null) shared?.markGroupShared(group, now);
  }

  Future<void> _firstConnect(int id) async {
    final server = AppScope.of(context).server;
    setState(() => _firstRun = false);
    await server?.refresh();
    if (!mounted) return;
    final host = server?.hosts
        .where((h) => h.id == '${PeriscopeServer.hostPrefix}$id')
        .firstOrNull;
    if (host != null) await _connect(host);
  }

  /// The welcome's two ways to start: a Periscope Server (its address, or
  /// the setup link from its log), or this device on its own.
  List<_AddChoice> _welcomeChoices() {
    final l = context.l10n;
    final server = AppScope.of(context).server;
    return <_AddChoice>[
      if (server != null)
        (
          icon: PsIcons.signIn,
          title: l.welcomeSignIn,
          body: l.welcomeSignInBody,
          go: () => unawaited(showServerSignIn(context, server)),
        ),
      (
        icon: PsIcons.laptop,
        title: l.welcomeWithout,
        body: l.welcomeWithoutBody,
        go: () => setState(() => _noServer = true),
      ),
    ];
  }

  /// Add: a computer (installing Periscope), a host (RDP, VNC or SSH),
  /// hosts from elsewhere, or what's on this network, as the web console's.
  /// What Add offers, in its sheet and laid out in the empty list alike (the
  /// web console's choices).
  List<_AddChoice> _addChoices() {
    final l = context.l10n;
    final signedIn = AppScope.of(context).server?.signedIn ?? false;
    return <_AddChoice>[
      if (signedIn)
        (
          icon: PsIcons.monitorArrowUp,
          title: l.computersAdd,
          body: l.hostsAddComputerBody,
          go: () => unawaited(_addComputer()),
        ),
      (
        icon: PsIcons.plus,
        title: l.hostsAdd,
        body: l.hostsAddHostBody,
        go: () => unawaited(_addHost()),
      ),
      (
        icon: PsIcons.trayArrowDown,
        title: l.hostsEmptyImport,
        body: l.hostsImportBody,
        go: () => unawaited(_import()),
      ),
      (
        icon: PsIcons.binoculars,
        title: l.hostsFindOnNetwork,
        body: l.hostsFindOnNetworkBody,
        go: _findHosts,
      ),
    ];
  }

  Future<void> _add() async {
    final pick = await showChooser<VoidCallback>(
      context,
      title: context.l10n.hostsAddChoose,
      options: <ChooserOption<VoidCallback>>[
        for (final c in _addChoices())
          ChooserOption<VoidCallback>(
            icon: c.icon,
            title: c.title,
            body: c.body,
            value: c.go,
          ),
      ],
    );
    pick?.call();
  }

  Future<void> _addComputer({bool another = false}) async {
    final server = AppScope.of(context).server;
    if (server == null) return;
    await showAddComputer(
      context,
      server,
      another: another,
      onMany: widget.onShowDeploy,
    );
    unawaited(server.refresh());
  }

  /// Picks or unpicks a server's computer, or one of this device's own
  /// hosts, to act on with others.
  void _toggle(Host host) {
    final d = AppScope.of(context).server?.deviceFor(host);
    if (d != null) {
      if (!d.manage || d.temporary) return;
      setState(() {
        if (!_picked.remove(d.id)) _picked.add(d.id);
      });
      return;
    }
    if (!_ownHost(host)) return;
    setState(() {
      if (!_pickedHosts.remove(host.id)) _pickedHosts.add(host.id);
    });
  }

  /// One of this device's own saved hosts (not a server's computer, one
  /// shared with this person, or a quick connection).
  bool _ownHost(Host host) =>
      !host.fromServer && !host.sharedWithMe && !host.id.startsWith('quick:');

  void _clearPicks() => setState(() {
    _picked.clear();
    _pickedHosts.clear();
  });

  /// "2 Computers and 3 Hosts", for a dialog's title.
  String _what(int computers, int hosts) {
    final l = context.l10n;
    if (computers > 0 && hosts > 0) {
      return l.pickedBoth(l.pickedComputers(computers), l.pickedHosts(hosts));
    }
    return computers > 0 ? l.pickedComputers(computers) : l.pickedHosts(hosts);
  }

  /// Moves [ids] (server computers) and [own] (this device's hosts) to a
  /// group picked as one host's is ([title]; [current] for one thing).
  /// Whether anything moved.
  Future<bool> _moveMany(
    String title,
    List<int> ids,
    List<Host> own, {
    String? current,
    bool hasCurrent = false,
  }) async {
    final scope = AppScope.of(context);
    final server = scope.server;
    final hosts = scope.hosts;
    final group = await _pickGroup(
      title,
      current: current,
      hasCurrent: hasCurrent,
      allowNone: ids.isEmpty,
    );
    if (group == null || !mounted) return false;
    final name = group.$1;
    final l = context.l10n;
    final moved = name == null ? l.bulkMovedOut : l.bulkMovedTo(name);
    // This device's first (they can't fail), then the server's computers,
    // whose answer (or what didn't move, and why) says it for both.
    for (final h in own) {
      final latest = hosts.hosts.where((x) => x.id == h.id).firstOrNull;
      if (latest == null || latest.group == name) continue;
      await hosts.update(
        latest.copyWith(group: name, clearGroup: name == null),
      );
    }
    if (!mounted) return true;
    if (ids.isNotEmpty && server != null) {
      await runBulk(context, server, ids, 'move', group: name, done: moved);
      unawaited(server.refresh());
    } else {
      ScaffoldMessenger.of(context).toast(moved);
    }
    return true;
  }

  /// Tags or untags [ids] and [own] with a tag asked for once, kept as a
  /// computer's tag is (lowercase, letters, digits, dashes and dots) on
  /// both, so they match.
  Future<bool> _tagMany(
    List<int> ids,
    List<Host> own, {
    required bool add,
  }) async {
    final l = context.l10n;
    final scope = AppScope.of(context);
    final server = scope.server;
    final hosts = scope.hosts;
    final computers = server?.devices ?? const <ServerDevice>[];
    final typed = await askText(
      context,
      title: add ? l.bulkTagTitle : l.bulkUntagTitle,
      label: l.deviceTagLabel,
      maxLength: maxTagLength,
      hint: l.deviceTagHint,
      helper: l.bulkTagHint,
      confirm: add ? l.bulkTag : l.bulkUntag,
      // To add, every tag in use; to remove, only those on what's picked.
      suggestions: <String>{
        for (final d in computers)
          if (add || ids.contains(d.id)) ...d.tags,
        for (final h in add ? hosts.hosts : own) ...h.tags,
      }.toList()..sort(),
      names: <String>[
        for (final id in ids)
          for (final d in computers)
            if (d.id == id) d.name,
        for (final h in own) h.label,
      ],
    );
    if (typed == null || !mounted) return false;
    final tag = cleanTag(typed);
    if (tag.isEmpty) return false;
    // Each host on this device, answered as the server answers a
    // computer's (devices.rs retag): never "removed" of a tag it didn't
    // have, or "added" where it couldn't be.
    final local = <BulkResult>[];
    for (final h in own) {
      final latest = hosts.hosts.where((x) => x.id == h.id).firstOrNull;
      if (latest == null) continue;
      final did = retag(cleanTags(latest.tags), tag, add: add);
      if (did.what.changed) {
        await hosts.update(latest.copyWith(tags: did.tags));
      }
      local.add(
        BulkResult(
          latest.label,
          switch (did.what) {
            Retagged.added => l.bulkTagAdded(tag),
            Retagged.removed => l.bulkTagRemoved(tag),
            Retagged.alreadyHad => l.bulkTagAlready(tag),
            Retagged.didNotHave => l.bulkTagDidNotHave(tag),
            Retagged.full => l.bulkTagFull(maxTags),
          },
          ok: did.what != Retagged.full,
          changed: did.what.changed,
        ),
      );
    }
    if (!mounted) return true;
    await runBulk(
      context,
      server,
      server == null ? const <int>[] : ids,
      add ? 'tag_add' : 'tag_remove',
      tag: tag,
      also: local,
      // What's true of all of them: how many it changed anything for.
      summary: (changed, total) => switch (tagSummary(changed, total)) {
        TagSummary.all => l.bulkAllDone(total),
        TagSummary.none =>
          add ? l.bulkTagAllHad(total, tag) : l.bulkTagNoneHad(total, tag),
        TagSummary.some =>
          add
              ? l.bulkTagAddedSome(tag, changed, total)
              : l.bulkTagRemovedSome(tag, changed, total),
      },
    );
    if (ids.isNotEmpty) unawaited(server?.refresh());
    return true;
  }

  /// Deletes [own] after asking once, as one host's Delete does.
  Future<bool> _deleteMany(List<Host> own) async {
    final l = context.l10n;
    final scope = AppScope.of(context);
    // Said to go from the web console only where one of them is there.
    final synced =
        scope.settings.syncWeb &&
        (scope.server?.signedIn ?? false) &&
        own.any((h) => scope.shared?.isMirrored(h.id) ?? false);
    final go = await showPsDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: DialogTitle(l.bulkDeleteTitle(_what(0, own.length))),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(synced ? l.bulkDeleteBodyApp : l.bulkDeleteBodyLocal),
            const SizedBox(height: Tk.s3),
            // Which, as the web console lists them.
            PickedNames(<String>[for (final h in own) h.label]),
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
            child: Text(l.bulkDelete),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return false;
    for (final host in own) {
      await scope.tunnels.stopAll(host);
      await scope.vault.forget(host.id);
      await scope.previews.forget(host.id);
      await scope.hosts.remove(host.id);
    }
    if (mounted) setState(() => _pickedHosts.removeAll(own.map((h) => h.id)));
    return true;
  }

  /// The bar for what's picked (server computers, this device's hosts or
  /// both): the same actions as the web's, each where it applies.
  Widget _selectionBar(BuildContext context, PeriscopeServer? server) {
    final l = context.l10n;
    final c = PsColors.of(context);
    // What the filters show now (not the last frame's).
    final shownComputers = server == null
        ? const <Host>[]
        : _filtered(server.hosts);
    final ids = <int>[
      for (final h in shownComputers)
        if (_device(h) case final d? when _picked.contains(d.id)) d.id,
    ];
    final allOwn = _filtered(AppScope.of(context).hosts.hosts)
        .where(_ownHost)
        .toList();
    final own = allOwn.where((h) => _pickedHosts.contains(h.id)).toList();
    // Select All takes what can be seen, not what's folded away.
    final unfolded = <String>{
      for (final sec in _drawn)
        if (!sec.collapsed) ...sec.hosts.map((h) => h.id),
    };
    final shownOwn = allOwn.where((h) => unfolded.contains(h.id)).toList();
    final admin = server?.role == 'admin';
    Future<void> after(Future<bool> run) async {
      if (await run && mounted) _clearPicks();
    }

    // Only what's shown: a filter hides the rest, and acting on what
    // can't be seen would surprise.
    final manageable = <int>[
      for (final h in shownComputers)
        if (_device(h) case final d?
            when d.manage && !d.temporary && unfolded.contains(h.id))
          d.id,
    ];
    final count = ids.length + own.length;
    final runnable = <(int, String)>[
      for (final id in ids)
        if (server?.devices.where((d) => d.id == id).firstOrNull
            case final d? when d.commands != null)
          (d.id, d.name),
    ];
    return Material(
      color: c.surfaceRaised,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tk.radius),
        side: BorderSide(color: c.borderStrong),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Tk.s2, vertical: 6),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              IconButton(
                tooltip: l.computersClearSelection,
                icon: const Icon(PsIcons.xCircle),
                onPressed: _clearPicks,
              ),
              Padding(
                padding: const EdgeInsets.only(right: Tk.s2),
                child: Text(
                  l.computersSelected(count),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (count < manageable.length + shownOwn.length)
                TextButton(
                  onPressed: () => setState(() {
                    _picked.addAll(manageable);
                    _pickedHosts.addAll(shownOwn.map((h) => h.id));
                  }),
                  child: Text(l.hostsSelectAll),
                ),
              // What only computers do shows when computers are picked.
              if (ids.isNotEmpty && server != null)
                TextButton.icon(
                  onPressed: () => after(
                    runBulk(
                      context,
                      server,
                      ids,
                      'wake',
                      wentFor: (ids) => unawaited(_watchWakeMany(ids)),
                    ),
                  ),
                  icon: const Icon(PsIcons.lightning, size: 18),
                  label: Text(l.bulkWake),
                ),
              TextButton.icon(
                onPressed: () => after(
                  _moveMany(
                    l.bulkMovePickedTitle(_what(ids.length, own.length)),
                    ids,
                    own,
                  ),
                ),
                icon: const Icon(PsIcons.squaresFour, size: 18),
                label: Text(l.bulkMove),
              ),
              TextButton.icon(
                onPressed: () => after(_tagMany(ids, own, add: true)),
                icon: const Icon(PsIcons.plus, size: 18),
                label: Text(l.bulkTag),
              ),
              TextButton(
                onPressed: () => after(_tagMany(ids, own, add: false)),
                child: Text(l.bulkUntag),
              ),
              if (admin && ids.isNotEmpty && server != null)
                TextButton.icon(
                  onPressed: () =>
                      after(runBulk(context, server, ids, 'update')),
                  icon: const Icon(PsIcons.arrowCircleUp, size: 18),
                  label: Text(l.bulkUpdate),
                ),
              // Run Command for the picked computers it's offered for (the
              // server's word), as the web console's bar.
              if (server != null && runnable.isNotEmpty)
                TextButton.icon(
                  onPressed: () => unawaited(
                    showRunCommand(context, server, devices: runnable),
                  ),
                  icon: const Icon(PsIcons.codeBlock, size: 18),
                  label: Text(l.runCommand),
                ),
              // Removing a computer and deleting a host are different
              // things, each asked about on its own.
              if (ids.isNotEmpty && own.isNotEmpty)
                // Says why on a tap, as the web console's does.
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: c.textFaint),
                  onPressed: () =>
                      ScaffoldMessenger.of(context)
                          .toast(l.bulkMixedRemove, error: true),
                  icon: const Icon(PsIcons.minusCircle, size: 18),
                  label: Text(l.bulkRemove),
                )
              else if (ids.isNotEmpty && server != null)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: c.danger),
                  onPressed: () => after(bulkRemove(context, server, ids)),
                  icon: const Icon(PsIcons.minusCircle, size: 18),
                  label: Text(l.bulkRemove),
                )
              else
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: c.danger),
                  onPressed: () => after(_deleteMany(own)),
                  icon: const Icon(PsIcons.trash, size: 18),
                  label: Text(l.bulkDelete),
                ),
            ],
          ),
        ),
      ),
    );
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
        await _wakeAny(host);
      case HostAction.openRelated:
        final device = scope.server?.deviceFor(host);
        if (device == null) return;
        final local = localHostsFor(device, scope.hosts.hosts);
        if (local.isEmpty) return;
        final pick = local.length == 1
            ? local.first
            : await showPsDialog<Host>(
                context: context,
                builder: (ctx) => SimpleDialog(
                  title: DialogTitle(context.l10n.hostAlsoSaved),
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
        if (await showHostEditor(context, existing: host, agentTip: true)) {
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
          // Said, with Edit for the copy, as the web console says it.
          ScaffoldMessenger.of(context).toast(
            context.l10n.computersDuplicated(copy.label),
            action: SnackBarAction(
              label: context.l10n.commonEdit,
              onPressed: () => unawaited(_act(copy, HostAction.edit)),
            ),
          );
        }
      case HostAction.power:
        // A server's computer through its own agent, or over a saved SSH
        // login at its own address on its network while that can't be
        // asked (showPower finds it; never the server's address).
        final done = await showPower(context, host, device: _device(host));
        // Restarted through its agent: its card shows the steps, and it's
        // said once it's back, with Connect.
        final device = _device(host);
        final server = scope.server;
        if (mounted &&
            device != null &&
            server != null &&
            (done == PowerAction.restart || done == PowerAction.restartSafe)) {
          _watchRestart(server, device.id, host);
          unawaited(server.refresh());
          return;
        }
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
          messenger.toast(failed, error: true);
        }
      case HostAction.share when host.fromServer:
        final server = scope.server;
        final d = _device(host);
        if (server != null && d != null) {
          if (await showShareComputer(context, server, d.id)) {
            unawaited(server.refresh());
          }
        }
      case HostAction.share:
        final server = scope.server;
        if (server == null) return;
        final now = await showShareHost(context, server, host);
        if (now != null) {
          scope.shared?.markSharedOut(
            host.id,
            now.everyone || now.people > 0,
            everyone: now.everyone,
            people: now.people,
          );
        }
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
            .toast(context.l10n.hostSavedCopy(host.label));
      case HostAction.select:
        _toggle(host);
      case HostAction.updateAgent:
        final server = scope.server;
        final d = _device(host);
        if (server != null && d != null) {
          await updateComputerAgent(context, server, d.id);
        }
      case HostAction.remove:
        final server = scope.server;
        final d = _device(host);
        if (server != null &&
            d != null &&
            // One computer's question, as its page asks it (and the web's
            // card): its name, and Uninstall the Agent Too.
            await (d.temporary
                ? endHelpSession(context, server, d.id, host.label)
                : removeComputer(
                    context,
                    server,
                    d.id,
                    host.label,
                    online: d.online,
                  ))) {
          unawaited(server.refresh());
        }
      case HostAction.delete:
        if (!await deleteHostAsking(context, host)) return;
        if (mounted) setState(() => _pickedHosts.remove(host.id));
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

    final server = scope.server;
    final body = Scaffold(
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
            if (!scope.hosts.isLoaded) return const _ColdLoad();
            final all = scope.hosts.hosts;
            // The Periscope Server's computers, on or off as it says.
            final server = scope.server;
            final serverAll = server?.hosts ?? const <Host>[];
            _noteJoined(server, serverAll);
            _devices = <String, ServerDevice>{
              for (final d in server?.devices ?? const <ServerDevice>[])
                '${PeriscopeServer.hostPrefix}${d.id}': d,
            };
            for (final h in serverAll) {
              _status[h.id] = server!.statusOf(h);
            }
            // The server's computers sit with this device's hosts in their
            // groups; help sessions go first and others' last.
            ServerDevice? device(Host h) => _device(h);
            final helpAll = <Host>[];
            final serverShared = <Host>[];
            final serverOthers = <Host>[];
            final serverMine = <Host>[];
            for (final h in serverAll) {
              final d = device(h);
              if (d?.temporary ?? false) {
                helpAll.add(h);
              } else if (!(d?.manage ?? true)) {
                serverShared.add(h);
              } else if (!(d?.mine ?? true)) {
                // An admin's view of someone else's: under its owner, not
                // mixed into the admin's own groups.
                serverOthers.add(h);
              } else {
                serverMine.add(h);
              }
            }
            // Computers before saved hosts where nothing else orders them,
            // as the web console lists them.
            final hosts = _filtered(<Host>[...serverMine, ...all]);
            final others = _filtered(serverOthers);
            final help = _filtered(helpAll);
            final byId = <String, Host>{for (final h in all) h.id: h};
            // Others' hosts, kept together by who shared them.
            final sharedHere = _sharedHere();
            final owners = <String, String>{
              for (final s in sharedHere) s.host.id: s.owner,
              for (final h in serverShared) h.id: device(h)?.owner ?? '',
            };
            final sharedAll = <Host>[for (final s in sharedHere) s.host];
            final order = <String, int>{
              for (final (i, h) in sharedAll.indexed) h.id: i,
            };
            final shared = <Host>[
              ..._filtered(serverShared),
              ..._filtered(sharedAll)
                ..sort((a, b) => order[a.id]!.compareTo(order[b.id]!)),
            ];
            final sections = _sections(
              hosts,
              scope.settings.collapsedGroups,
              help,
              shared,
              others: others,
            );
            final everything = <Host>[...all, ...serverAll, ...sharedAll];
            _everything = everything;
            _drawn = sections;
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

                // Compact is a table, as the web console's: its lines in
                // one bordered box.
                Widget framed(Widget sliver) => dense && !grid && split == null
                    ? DecoratedSliver(
                        decoration: BoxDecoration(
                          color: PsColors.of(context).surface,
                          borderRadius: BorderRadius.circular(Tk.radius),
                          border: Border.all(
                            color: PsColors.of(context).border,
                          ),
                        ),
                        sliver: SliverPadding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Tk.s1,
                          ),
                          sliver: sliver,
                        ),
                      )
                    : sliver;
                final syncOn =
                    scope.settings.syncWeb && (server?.signedIn ?? false);
                Widget card(Host host) => _draggableHost(
                  host,
                  enabled:
                      draggable &&
                      !_selecting &&
                      !host.fromServer &&
                      !host.sharedWithMe,
                  child: HostCard(
                    key: ValueKey<String>(host.id),
                    host: host,
                    // Whose it is, in the web console's words.
                    owner: switch (device(host)) {
                      final d? => computerOwnerLine(
                        context.l10n,
                        temporary: d.temporary,
                        mine: d.mine,
                        manage: d.manage,
                        owner: d.owner,
                        sharedWith: d.sharedWith,
                      ),
                      null => hostOwnerLine(
                        context.l10n,
                        sharedBy: owners[host.id],
                        everyone:
                            sharesOut?.shareOf(host.id)?.everyone ?? false,
                        people: sharesOut?.shareOf(host.id)?.people ?? 0,
                        sharedOut: sharesOut?.isSharedOut(host.id) ?? false,
                      ),
                    },
                    // A tag on a card narrows the list to it, as the Tags
                    // filter (and the web console's tag pills) do.
                    onTag: (t) => setState(
                      () =>
                          _search.text = toggleToken(_search.text, tagToken(t)),
                    ),
                    tagOn: (t) => hasToken(_search.text, tagToken(t)),
                    synced:
                        syncOn &&
                        _ownHost(host) &&
                        (scope.shared?.isMirrored(host.id) ?? false),
                    selecting: _selecting,
                    selected: switch (device(host)) {
                      final d? => _picked.contains(d.id),
                      null => _pickedHosts.contains(host.id),
                    },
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
                    fresh: _joined.contains(host.id),
                    activeTunnels: scope.tunnels.activeCount(host),
                    via: host.jumpHostId == null ? null : byId[host.jumpHostId],
                    connected: scope.sessions.sessions.any(
                      (s) => s.host.id == host.id,
                    ),
                    onConnect: _selecting
                        ? () => _toggle(host)
                        : () => _connect(host),
                    onAction: (a) => _act(host, a),
                  ),
                );

                final nothing =
                    all.isEmpty && serverAll.isEmpty && sharedAll.isEmpty;
                final signedIn = server?.signedIn ?? false;
                final serverLoading = signedIn && !server!.loaded;
                final serverError = signedIn && server!.loaded
                    ? server.error
                    : null;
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
                                hosts: everything,
                                status: _status,
                                probing: _probing,
                                // A saved host of yours (woken, or set up
                                // to be), or a computer you may wake.
                                canWake:
                                    all.isNotEmpty ||
                                    (server?.devices ?? const <ServerDevice>[])
                                        .any(
                                          (d) =>
                                              d.canWake &&
                                              d.manage &&
                                              !d.temporary,
                                        ),
                                // The empty list offers the choices itself.
                                onAdd: nothing ? null : _add,
                                onWake: _openWake,
                                inUse: everything
                                    .where((h) => _statusWord(h) == 'in-use')
                                    .length,
                                onHelp: server?.signedIn ?? false
                                    ? () => unawaited(
                                        showHelpSomeone(context, server!),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                          // An admin's new server: add this computer.
                          if (_showFirst(
                            server,
                            nothing,
                            all.isNotEmpty || sharedAll.isNotEmpty,
                          ))
                            SliverPadding(
                              padding: EdgeInsets.symmetric(horizontal: pad),
                              sliver: SliverFillRemaining(
                                hasScrollBody: false,
                                child: FirstComputer(
                                  key: _firstKey,
                                  server: server!,
                                  onConnect: (id) =>
                                      unawaited(_firstConnect(id)),
                                  onDone: () =>
                                      setState(() => _firstRun = false),
                                  onAnother: () =>
                                      unawaited(_addComputer(another: true)),
                                  onMany: widget.onShowDeploy,
                                  onHost: () => unawaited(_addHost()),
                                ),
                              ),
                            )
                          // Signed in and the server's list isn't in yet:
                          // not "No computers yet", which may be untrue.
                          else if (nothing && serverLoading)
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: LoadState(
                                error: null,
                                onRetry: () => unawaited(server.refresh()),
                              ),
                            )
                          else if (nothing) ...<Widget>[
                            // The server's list couldn't be read: why, and
                            // Try Again, above what can still be added here.
                            if (serverError != null)
                              SliverPadding(
                                padding: EdgeInsets.fromLTRB(
                                  pad,
                                  Tk.s4,
                                  pad,
                                  0,
                                ),
                                sliver: SliverToBoxAdapter(
                                  child: LoadErrorBanner(
                                    error: serverError,
                                    onRetry: () => unawaited(server!.refresh()),
                                  ),
                                ),
                              ),
                            SliverFillRemaining(
                              hasScrollBody: false,
                              // First launch, with no server: a welcome
                              // with the two ways to start. Never signed in,
                              // not "not signed in yet": the token is read
                              // after the first frame.
                              child:
                                  scope.settings.serverUrl == null && !_noServer
                                  ? _EmptyState(
                                      welcome: true,
                                      choices: _welcomeChoices(),
                                      onQuick: () {},
                                    )
                                  : _EmptyState(
                                      choices: _addChoices(),
                                      onQuick: () => showQuickConnect(context),
                                    ),
                            ),
                          ] else ...<Widget>[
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
                                    _filterBar(context, everything),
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
                                help.isEmpty &&
                                shared.isEmpty &&
                                others.isEmpty &&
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
                                        icon: section.help
                                            ? PsIcons.headset
                                            : section.shared
                                            ? PsIcons.handArrowDown
                                            : null,
                                        onDrop:
                                            draggable &&
                                                !section.help &&
                                                !section.shared &&
                                                !section.others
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
                                        note: section.note,
                                        onMoveAll:
                                            section.group == null &&
                                                !section.help &&
                                                !section.shared &&
                                                !section.others &&
                                                section.hosts.any(_ownHost)
                                            ? () {
                                                final own = section.hosts
                                                    .where(_ownHost)
                                                    .toList();
                                                unawaited(
                                                  _moveMany(
                                                    context.l10n
                                                        .bulkMovePickedTitle(
                                                          _what(0, own.length),
                                                        ),
                                                    const <int>[],
                                                    own,
                                                  ),
                                                );
                                              }
                                            : null,
                                        onRename: section.group == null
                                            ? null
                                            : () =>
                                                  _renameGroup(section.group!),
                                        // Ungroup and Share are for this
                                        // device's hosts in it; a server
                                        // computer is always in a group, and
                                        // shared on its own.
                                        onUngroup:
                                            section.group == null ||
                                                !scope.hosts.allGroups.contains(
                                                  section.group,
                                                )
                                            ? null
                                            : () => scope.hosts.renameGroup(
                                                section.group!,
                                                null,
                                              ),
                                        onShare:
                                            section.group == null ||
                                                !scope.hosts.allGroups.contains(
                                                  section.group,
                                                ) ||
                                                server == null ||
                                                !scope.settings.syncWeb
                                            ? null
                                            : () => unawaited(
                                                _shareGroup(
                                                  server,
                                                  section.group!,
                                                ),
                                              ),
                                        shared:
                                            section.group == null ||
                                                !scope.hosts.allGroups.contains(
                                                  section.group,
                                                ) ||
                                                !scope.settings.syncWeb
                                            ? null
                                            : scope.shared?.shareOfGroup(
                                                section.group!,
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
                                    sliver: framed(
                                      split != null
                                          ? _splitRows(
                                              count: section.hosts.length,
                                              widths: split,
                                              // As tall as the taller side.
                                              height: null,
                                              gap: grid
                                                  ? Tk.s4
                                                  : (dense ? Tk.s1 : Tk.s3),
                                              cell: (j) =>
                                                  card(section.hosts[j]),
                                              sameHeight: !dense,
                                            )
                                          : grid
                                          // Rows of cards, each row as tall
                                          // as its tallest card, so a card's
                                          // tags and whose it is wrap onto
                                          // more lines rather than being cut
                                          // off (the web console's grid).
                                          ? SliverList.separated(
                                              itemCount:
                                                  (section.hosts.length /
                                                          columns)
                                                      .ceil(),
                                              separatorBuilder: (_, _) =>
                                                  const SizedBox(height: Tk.s4),
                                              itemBuilder: (context, r) =>
                                                  IntrinsicHeight(
                                                    child: Row(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .stretch,
                                                      children: <Widget>[
                                                        for (
                                                          var k = 0;
                                                          k < columns;
                                                          k++
                                                        ) ...<Widget>[
                                                          if (k > 0)
                                                            const SizedBox(
                                                              width: Tk.s4,
                                                            ),
                                                          SizedBox(
                                                            width: cardWidth,
                                                            child:
                                                                r * columns +
                                                                        k <
                                                                    section
                                                                        .hosts
                                                                        .length
                                                                ? card(
                                                                    section
                                                                        .hosts[r *
                                                                            columns +
                                                                        k],
                                                                  )
                                                                : null,
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                  ),
                                            )
                                          : SliverList.separated(
                                              itemCount:
                                                  (section.hosts.length /
                                                          listColumns)
                                                      .ceil(),
                                              // Rows as the web console's
                                              // list: a hairline between, no
                                              // box around each.
                                              separatorBuilder: (_, _) =>
                                                  Divider(
                                                    height: 1,
                                                    thickness: 1,
                                                    color: PsColors.of(context)
                                                        .border,
                                                  ),
                                              itemBuilder: (context, r) {
                                                Widget at(int j) =>
                                                    card(section.hosts[j]);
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
    // Picking computers: their bar over the list's foot, and back lets go of
    // them before it leaves.
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clearPicks();
      },
      child: Stack(
        children: <Widget>[
          body,
          if (_selecting)
            Positioned(
              left: Tk.s4,
              right: Tk.s4,
              bottom: Tk.s4 + MediaQuery.paddingOf(context).bottom,
              child: Center(child: _selectionBar(context, server)),
            ),
        ],
      ),
    );
  }

  Widget _filterBar(BuildContext context, List<Host> all) {
    final c = PsColors.of(context);
    final tags = <String>{for (final h in all) ...h.tags}.toList()..sort();
    final protocols = <Protocol>{for (final h in all) h.protocol};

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
        prefixIcon: Icon(PsIcons.magnifyingGlass, size: 19, color: c.textFaint),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: context.l10n.commonClear,
                icon: const Icon(PsIcons.xCircle, size: 16),
                onPressed: () => setState(_search.clear),
              ),
      ),
    );
    final phone = MediaQuery.sizeOf(context).width < 600;
    // Few tags: chips under the filters, as the web console's, where
    // there's room; many (or a phone): one Tags menu.
    final tagChips = !phone && tags.isNotEmpty && tags.length <= tagChipsMax;
    final tagsOn = <String>{
      for (final t in tags)
        if (hasToken(_search.text, tagToken(t))) t,
    };
    void toggleTag(String t) =>
        setState(() => _search.text = toggleToken(_search.text, tagToken(t)));
    void clearTags() => setState(() {
      var text = _search.text;
      for (final t in tagsOn) {
        text = toggleToken(text, tagToken(t));
      }
      _search.text = text;
    });
    final controls = <Widget>[
      // Status, as the web console's: a menu on a phone, the choices in
      // a row where there's room.
      if (!phone)
        Padding(
          padding: const EdgeInsets.only(right: Tk.s2),
          // Its own width in the row, not all of it.
          child: IntrinsicWidth(
            child: PillChoice<_Show>(
              label: context.l10n.hostsStatus,
              options: <PillOption<_Show>>[
                for (final v in _Show.values)
                  PillOption<_Show>(v, v.label(context)),
              ],
              value: _show,
              onChanged: (v) => setState(() => _show = v),
            ),
          ),
        )
      else
        _StatusButton(
          value: _show,
          onChanged: (v) => setState(() => _show = v),
        ),
      if (protocols.length > 1)
        _TypeButton(
          // Periscope's own first, then as the web console lists them.
          protocols: kindOrder.where(protocols.contains).toList(),
          selected: _protocols,
          onToggle: (p) => setState(
            () => _protocols.contains(p)
                ? _protocols.remove(p)
                : _protocols.add(p),
          ),
        ),
      if (tags.isNotEmpty && !tagChips)
        // Tags go in the search as tag: terms, as the web console's
        // chips put them, so the box shows what's narrowing the list.
        _TagsButton(
          tags: tags,
          selected: tagsOn,
          onToggle: toggleTag,
          onClear: clearTags,
        ),
      // A phone has one button for both, so the filters fit.
      if (!phone)
        _SortButton(
          value: AppScope.of(context).settings.hostSort,
          onChanged: AppScope.of(context).settings.setHostSort,
        ),
      _ViewButton(settings: AppScope.of(context).settings, withSort: phone),
      // Whenever something narrows the list, the way back to all of it.
      if (_filtering)
        TextButton.icon(
          onPressed: _clearFilters,
          icon: const Icon(PsIcons.x, size: 16),
          label: Text(context.l10n.hostsClearFilters),
        ),
      // A wide window rechecks with a button, as the web console's; a
      // phone, with a pull.
      if (!phone)
        IconButton(
          tooltip: context.l10n.hostsRecheckAll,
          onPressed: _probing ? null : () => unawaited(_refresh()),
          icon: _probing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: PsSpinner(strokeWidth: 2),
                )
              : const Icon(PsIcons.arrowClockwise, size: 18),
        ),
    ];
    // A phone: one row that scrolls sideways. Wider: they wrap onto a
    // second line rather than scroll out of sight.
    final filters = phone
        ? EdgeFade(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: controls),
            ),
          )
        : Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: Tk.s2,
            children: controls,
          );
    final chips = tagChips
        ? Padding(
            padding: const EdgeInsets.only(top: Tk.s3),
            child: _TagChips(
              tags: tags,
              on: tagsOn,
              onToggle: toggleTag,
              onClear: clearTags,
            ),
          )
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        // A wide window has room for the filters beside the search, which
        // gives the hosts another row.
        if (constraints.maxWidth >= 1100) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  SizedBox(width: 280, child: search),
                  const SizedBox(width: Tk.s4),
                  Expanded(child: filters),
                ],
              ),
              ?chips,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            search,
            const SizedBox(height: Tk.s3),
            filters,
            ?chips,
          ],
        );
      },
    );
  }
}

/// Up to how many tags show as chips under the filters, as the web
/// console's; beyond it, one Tags menu.
const int tagChipsMax = 8;

/// A few tags as chips, as the web console's: one tap narrows the list to
/// it, another lets it go.
class _TagChips extends StatelessWidget {
  const _TagChips({
    required this.tags,
    required this.on,
    required this.onToggle,
    required this.onClear,
  });

  final List<String> tags;
  final Set<String> on;
  final ValueChanged<String> onToggle;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.l10n.hostsTags,
      container: true,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          for (final t in tags)
            FilterChip(
              label: Text(t),
              selected: on.contains(t),
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onToggle(t),
            ),
          if (on.isNotEmpty)
            TextButton(
              onPressed: onClear,
              child: Text(context.l10n.hostsClearTags),
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.hosts,
    required this.status,
    required this.probing,
    required this.canWake,
    required this.onAdd,
    required this.onWake,
    this.inUse = 0,
    this.onHelp,
  });

  /// Everything listed: this device's hosts, the server's computers and
  /// what others shared, counted together, as the web console counts.
  final List<Host> hosts;
  final Map<String, Reachability> status;
  final bool probing;

  /// Something here can be woken, or set up to be: Wake shows.
  final bool canWake;

  /// Add, or null while the empty list shows the choices.
  final VoidCallback? onAdd;
  final VoidCallback onWake;

  /// Help Someone, signed in to a server.
  final VoidCallback? onHelp;

  /// How many of them someone is connected to.
  final int inUse;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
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
            if (!probing && inUse > 0) context.l10n.hostsInUseCount(inUse),
          ].join(', ');

    // The page's own name, as every page has: the shared page header, its
    // actions labeled on a wide page and icons on a phone.
    return PageHeader(
      title: l.navHosts,
      introWidget: Text(
        summary,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TypeRoles.body.style(c.textSecondary),
      ),
      actions: <PageAction>[
        // Only where there's something to wake, or to set up for it, as
        // the web console's.
        if (canWake)
          PageAction(
            icon: PsIcons.lightning,
            label: l.commonWake,
            onPressed: onWake,
          ),
        if (onHelp case final help?)
          PageAction(
            icon: PsIcons.headset,
            label: l.serverHelpSomeone,
            onPressed: help,
          ),
        if (onAdd case final add?)
          PageAction(
            icon: PsIcons.plus,
            label: l.hostsAddChoose,
            primary: true,
            onPressed: add,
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
      // A long label wraps rather than running off the menu.
      Flexible(child: Text(label)),
    ],
  ),
);

class _NoMatches extends StatelessWidget {
  const _NoMatches({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = PsColors.of(context);
    // As the web console's: a magnifier, what to try, and Clear Filters.
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Tk.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(PsIcons.magnifyingGlass, size: 36, color: c.textFaint),
            const SizedBox(height: Tk.s3),
            Text(context.l10n.computersNoMatch, style: t.titleMedium),
            const SizedBox(height: Tk.s1),
            Text(
              context.l10n.activityNoMatchBody,
              textAlign: TextAlign.center,
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: Tk.s3),
            OutlinedButton(
              onPressed: onClear,
              child: Text(context.l10n.hostsClearFilters),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of Add's choices.
typedef _AddChoice = ({
  IconData icon,
  String title,
  String body,
  VoidCallback go,
});

/// Nothing listed yet: the mark, and Add's choices themselves rather than a
/// button that opens them, as the web console's empty list has it. Quick
/// Connect under them, for a machine to reach once without saving it.
class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.choices,
    required this.onQuick,
    this.welcome = false,
  });

  final List<_AddChoice> choices;
  final VoidCallback onQuick;

  /// The first launch's welcome: its words, and no Quick Connect.
  final bool welcome;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;

    Widget choice(_AddChoice a) => Padding(
      padding: const EdgeInsets.only(bottom: Tk.s3),
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tk.radius),
          side: BorderSide(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: a.go,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Tk.s4,
              vertical: Tk.s3 + 2,
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: c.accentMuted,
                    borderRadius: BorderRadius.circular(Tk.radius),
                  ),
                  child: Icon(a.icon, size: 22, color: c.accent),
                ),
                const SizedBox(width: Tk.s3 + 2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(a.title, style: t.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        a.body,
                        style: t.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(Tk.s5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Center(child: PeriscopeMark(size: 64)),
              const SizedBox(height: Tk.s4),
              Text(
                welcome ? l.welcomeTitle : l.hostsEmptyTitle,
                style: t.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Tk.s2),
              Text(
                welcome ? l.welcomeBody : l.hostsEmptyBody,
                textAlign: TextAlign.center,
                style: t.bodyMedium?.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: Tk.s5),
              for (final a in choices) choice(a),
              if (!welcome)
                Center(
                  child: TextButton.icon(
                    onPressed: onQuick,
                    icon: const Icon(PsIcons.navigationArrow, size: 18),
                    label: Text(l.quickTitle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Connect to 198.51.100.10": offered above the results when the search text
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
      borderRadius: BorderRadius.circular(Tk.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Tk.s4),
          child: Row(
            children: <Widget>[
              Icon(PsIcons.navigationArrow, color: c.accent),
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
              Icon(PsIcons.navigationArrow, color: c.accent),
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
        popUpAnimationStyle: AnimationStyle.noAnimation,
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
          avatar: const Icon(PsIcons.sortAscending, size: 16),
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
      HostLayout.grid => PsIcons.gridFour,
      HostLayout.list => PsIcons.rows,
      HostLayout.dense => PsIcons.listDashes,
      HostLayout.auto => PsIcons.arrowsOutSimple,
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
        popUpAnimationStyle: AnimationStyle.noAnimation,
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
                label: const Icon(PsIcons.sortAscending, size: 18),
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
              leadingIcon: const Icon(PsIcons.xCircle, size: 18),
              onPressed: onClear,
              child: Text(l.hostsClearTags),
            ),
          ],
        ],
        builder: (context, menu, _) => FilterChip(
          avatar: Icon(PsIcons.tag, size: 15, color: c.textSecondary),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(label),
              const SizedBox(width: 2),
              const Icon(PsIcons.caretUpDown, size: 18),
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
    this.collapsed, {
    this.help = false,
    this.shared = false,
    this.others = false,
    this.note,
  });

  /// Another person's computers (an admin's view): not a place to move
  /// this device's hosts to.
  final bool others;

  /// Under the heading: what these are (the hosts kept in step with the
  /// web console).
  final String? note;

  /// Help sessions: computers someone brought in to be helped, first.
  final bool help;

  /// Hosts others shared with this person: theirs, not saved here.
  final bool shared;

  /// The group's name, or null for hosts in none.
  final String? group;

  /// What the header says; null draws no header.
  final String? name;
  final List<Host> hosts;
  final bool collapsed;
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
    this.note,
    this.onMoveAll,
    this.shared,
  });

  /// Who its hosts are shared with, when they are.
  final ({bool everyone, int people})? shared;

  final String name;
  final String? group;

  /// A line under the heading saying what these are.
  final String? note;

  /// Moves every one of this device's hosts here to a group (the hosts in
  /// no group's heading).
  final VoidCallback? onMoveAll;

  /// Before the name: help sessions and what's shared have their own.
  final IconData? icon;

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
  Widget build(BuildContext context) => LayoutBuilder(
    // Shared: said beside the count, or under the heading on a phone,
    // where it would leave no room for the name.
    builder: (context, box) => _build(context, narrow: box.maxWidth < 720),
  );

  Widget _build(BuildContext context, {required bool narrow}) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final motion = !MediaQuery.disableAnimationsOf(context);
    final drop = onDrop;
    final pill = switch (shared) {
      null => null,
      (everyone: true, people: _) => Pill(l.computersGroupSharedEveryone),
      (everyone: _, :final people) => Pill(l.computersGroupSharedWith(people)),
    };
    final line = _heading(context, c, t, l, motion, narrow ? null : pill);
    final row = pill == null || !narrow
        ? line
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              line,
              // In line with the name, past the caret.
              Padding(
                padding: const EdgeInsets.only(left: 32, bottom: Tk.s1),
                child: pill,
              ),
            ],
          );
    final note = this.note;
    final heading = note == null || collapsed
        ? row
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              row,
              Padding(
                padding: const EdgeInsets.fromLTRB(Tk.s1, Tk.s1, Tk.s2, Tk.s1),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          PsIcons.arrowsClockwise,
                          size: 14,
                          color: c.accent,
                        ),
                      ),
                      const SizedBox(width: Tk.s2),
                      Expanded(
                        child: Text(
                          note,
                          style: t.bodySmall?.copyWith(color: c.textSecondary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
    if (drop == null) return heading;
    return DragTarget<Host>(
      onWillAcceptWithDetails: (d) => d.data.group != group,
      onAcceptWithDetails: (d) => drop(d.data),
      builder: (context, candidates, _) => AnimatedContainer(
        duration: motion ? Tk.quick : Duration.zero,
        curve: Tk.ease,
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
    Widget? pill,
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
                  // The quick token, as the web console's caret.
                  duration: motion ? Tk.quick : Duration.zero,
                  curve: Tk.ease,
                  child: Icon(
                    PsIcons.caretDown,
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
                  constraints: BoxConstraints(
                    maxWidth: box.maxWidth * (pill == null ? 0.6 : 0.5),
                  ),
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
                if (pill != null) ...<Widget>[
                  const SizedBox(width: Tk.s2),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.25),
                    child: pill,
                  ),
                ],
                const SizedBox(width: Tk.s3),
                Expanded(child: Divider(color: c.border, height: 1)),
                if (onRename != null || onMoveAll != null)
                  PopupMenuButton<VoidCallback>(
                    popUpAnimationStyle: AnimationStyle.noAnimation,
                    tooltip: l.commonMore,
                    icon: Icon(
                      PsIcons.dotsThreeVertical,
                      size: 18,
                      color: c.textFaint,
                    ),
                    onSelected: (a) => a(),
                    itemBuilder: (_) => <PopupMenuEntry<VoidCallback>>[
                      if (onRename != null)
                        _headerItem(
                          onRename!,
                          PsIcons.pencilSimple,
                          l.hostsGroupRename,
                        ),
                      if (onMoveAll != null)
                        _headerItem(
                          onMoveAll!,
                          PsIcons.squaresFour,
                          l.hostsMoveAll,
                        ),
                      if (onUngroup != null)
                        _headerItem(
                          onUngroup!,
                          PsIcons.selectionSlash,
                          l.hostsGroupUngroup,
                        ),
                      if (onShare != null)
                        _headerItem(
                          onShare!,
                          PsIcons.shareNetwork,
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
          if (selected) Icon(PsIcons.check, size: 18, color: c.accent),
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
  final name = await showPsDialog<String>(
    context: context,
    builder: (_) =>
        _GroupNameDialog(title: title, action: action, initial: initial),
  );
  final trimmed = name?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Asks a group's name. Its own widget, so the field's controller lives as
/// long as the dialog does (through its closing fade), not just until it
/// answers.
class _GroupNameDialog extends StatefulWidget {
  const _GroupNameDialog({
    required this.title,
    required this.action,
    required this.initial,
  });

  final String title;
  final String action;
  final String initial;

  @override
  State<_GroupNameDialog> createState() => _GroupNameDialogState();
}

class _GroupNameDialogState extends State<_GroupNameDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: DialogTitle(widget.title),
      content: LabeledField(
        label: l.hostsGroupName,
        child: TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          // As a computer's group (the web console's field too).
          maxLength: 40,
          decoration: InputDecoration(),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_name.text),
          child: Text(widget.action),
        ),
      ],
    );
  }
}

/// The kinds (Agent, RDP, VNC, SSH, SFTP) as one menu, as the web's Kind.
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
              trailingIcon: kindIcon(p, size: 18),
              child: Text(p.label),
            ),
        ],
        builder: (context, menu, _) => FilterChip(
          avatar: on.length == 1
              ? kindIcon(on.single, size: 15, color: c.textSecondary)
              : Icon(PsIcons.shapes, size: 15, color: c.textSecondary),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(label),
              const SizedBox(width: 2),
              const Icon(PsIcons.caretUpDown, size: 18),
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

/// The Status choice, as the web console's: everything, or what answers
/// (in use or not), what someone's connected to, what's asleep (can be
/// woken), or what's off and can't be.
enum _Show {
  all,
  online,
  inUse,
  asleep,
  offline;

  String label(BuildContext context) {
    final l = context.l10n;
    return switch (this) {
      _Show.all => l.statusAll,
      _Show.online => l.statusOnline,
      _Show.inUse => l.statusInUse,
      _Show.asleep => l.statusAsleep,
      _Show.offline => l.statusOffline,
    };
  }
}

/// Status as a menu, for a phone.
class _StatusButton extends StatelessWidget {
  const _StatusButton({required this.value, required this.onChanged});

  final _Show value;
  final ValueChanged<_Show> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: Tk.s2),
      child: PopupMenuButton<_Show>(
        popUpAnimationStyle: AnimationStyle.noAnimation,
        tooltip: context.l10n.hostsStatus,
        initialValue: value,
        onSelected: onChanged,
        itemBuilder: (_) => <PopupMenuEntry<_Show>>[
          for (final v in _Show.values)
            CheckedPopupMenuItem<_Show>(
              value: v,
              checked: v == value,
              child: Text(v.label(context)),
            ),
        ],
        child: Chip(
          avatar: value == _Show.all
              ? const Icon(PsIcons.funnel, size: 16)
              : StatusDot(
                  status: switch (value) {
                    _Show.online || _Show.inUse => Reachability.reachable,
                    _Show.asleep => Reachability.sleeping,
                    _Show.offline => Reachability.unreachable,
                    _Show.all => Reachability.unknown,
                  },
                  size: 8,
                  announce: false,
                ),
          label: Text(
            value == _Show.all
                ? context.l10n.hostsStatus
                : value.label(context),
          ),
          backgroundColor: value == _Show.all
              ? null
              : PsColors.of(context).accentMuted,
        ),
      ),
    );
  }
}

/// The page before the saved hosts have loaded (a moment, from disk): its
/// title and the shape of the cards to come, not a bare spinner. Still, so
/// there's nothing to calm when motion is turned down.
class _ColdLoad extends StatelessWidget {
  const _ColdLoad();

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: BorderRadius.circular(Tk.radiusSm),
      ),
    );
    return Semantics(
      label: l.statusChecking,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 720;
          final pad = wide ? Tk.s5 : Tk.s4;
          final columns = (box.maxWidth / 300).floor().clamp(1, 4);
          final cell = math.max(
            0.0,
            (box.maxWidth - pad * 2 - Tk.s4 * (columns - 1)) / columns,
          );
          return SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.all(pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l.navHosts,
                  style: wide ? t.headlineMedium : t.headlineSmall,
                ),
                const SizedBox(height: Tk.s2),
                bar(160, 12),
                const SizedBox(height: Tk.s5),
                Wrap(
                  spacing: Tk.s4,
                  runSpacing: Tk.s5,
                  children: <Widget>[
                    for (var i = 0; i < columns * 2; i++)
                      SizedBox(
                        width: cell,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            AspectRatio(
                              aspectRatio: 16 / 10,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: c.surfaceRaised,
                                  borderRadius: BorderRadius.circular(
                                    Tk.radius,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: Tk.s3),
                            bar(cell * 0.5, 14),
                            const SizedBox(height: Tk.s2),
                            bar(cell * 0.3, 10),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
