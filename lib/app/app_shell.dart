import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'app_commands.dart';
import 'keyboard_shortcuts.dart';
import 'shell_menu.dart';
import 'sidebar.dart';

import '../core/platform/picture_in_picture.dart';
import '../core/platform/full_screen.dart';
import '../core/theme/tokens.dart';
import '../core/widgets/launch_reveal.dart';
import '../core/widgets/motion.dart';
import '../features/files/files_home.dart';
import '../features/hosts/model/host.dart';
import '../features/hosts/ui/hosts_screen.dart';
import '../features/sessions/session_manager.dart';
import '../features/sessions/sessions_view.dart';
import 'app_scope.dart';
import '../features/settings/settings_screen.dart';
import '../features/updates/update_banner.dart';
import '../features/updates/update_controller.dart';
import '../l10n/l10n.dart';
import '../features/import/incoming_files.dart';
import '../features/shortcuts/launcher_shortcuts.dart';

/// Top-level navigation.
///
/// A rail on anything desk-sized and a bottom bar on a phone. The breakpoint is
/// width rather than platform, so a resized desktop window and a tablet both
/// behave sensibly.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  /// The phone's bottom bar, out of the way while a list is scrolled down
  /// and back as soon as it's scrolled up.
  bool _barHidden = false;
  SessionManager? _sessions;

  /// Watched for the dot on Settings when an update is waiting.
  UpdateController? _updates;

  /// Watched for the sidebar: whether it's open, and the favorites in it.
  Listenable? _sidebarSources;
  int _seenGeneration = 0;

  /// The screens, kept by identity across layouts. Rotating a phone crosses
  /// the width where the bottom bar gives way to a rail, which puts the body
  /// somewhere else in the tree; without this key Flutter would rebuild it
  /// from scratch there, and every open session would reconnect.
  final GlobalKey _bodyKey = GlobalKey();

  static const int _hostsIndex = 0;

  /// Holds focus when nothing inside does, so the app's shortcuts hear keys.
  final FocusNode _focus = FocusNode(debugLabel: 'AppShell');

  /// A phone in either orientation, as opposed to a tablet or a window.
  static bool _isPhone(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide < 600;
  static const int _sessionsIndex = 2;
  static const int _settingsIndex = 3;

  @override
  void initState() {
    super.initState();
    FullScreen.instance.addListener(_rebuild);
    PictureInPicture.instance.addListener(_rebuild);
    IncomingFiles(() => context).start();
    FocusManager.instance.addListener(_keepFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepFocus());
  }

  /// The shell's route, whose page focus falls back to, and the navigator
  /// it's in: the page's own scopes lie between the two.
  ModalRoute<Object?>? _route;
  FocusNode? _navigatorFocus;

  /// Takes focus back when it has fallen to the shell's own page (at
  /// startup, or once a search field lets go of it): keys go from what has
  /// focus up through its ancestors, so from there they'd never reach the
  /// shortcuts. Not while the window is in the background, where the system
  /// parks focus at the top and gives it back to what had it on return, nor
  /// under a dialog or a page pushed over the shell.
  void _keepFocus() {
    if (!mounted || _focus.hasFocus || !_focus.canRequestFocus) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    final route = _route;
    if (route != null && !route.isCurrent) return;
    final primary = FocusManager.instance.primaryFocus;
    final page = _focus.ancestors.takeWhile((n) => n != _navigatorFocus);
    if (primary is FocusScopeNode && page.contains(primary)) {
      _focus.requestFocus();
    }
  }

  void _rebuild() => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _navigatorFocus = Navigator.maybeOf(context)?.focusNode;
    final updates = AppScope.of(context).updates;
    if (!identical(updates, _updates)) {
      _updates?.removeListener(_rebuild);
      _updates = updates?..addListener(_rebuild);
    }
    final scope = AppScope.of(context);
    final sources = Listenable.merge(<Listenable>[scope.settings, scope.hosts]);
    _sidebarSources?.removeListener(_rebuild);
    _sidebarSources = sources..addListener(_rebuild);
    final sessions = AppScope.of(context).sessions;
    if (!identical(sessions, _sessions)) {
      _sessions?.removeListener(_onSessionsChanged);
      _sessions = sessions..addListener(_onSessionsChanged);
      _seenGeneration = sessions.openedGeneration;
    }
  }

  @override
  void dispose() {
    FullScreen.instance.removeListener(_rebuild);
    PictureInPicture.instance.removeListener(_rebuild);
    FocusManager.instance.removeListener(_keepFocus);
    _focus.dispose();
    _updates?.removeListener(_rebuild);
    _sidebarSources?.removeListener(_rebuild);
    _sessions?.removeListener(_onSessionsChanged);
    super.dispose();
  }

  /// Tells the main screens' ☰ buttons whether there's a drawer to open.
  void _hasDrawer(bool has) {
    if (shellHasDrawer.value == has) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => shellHasDrawer.value = has,
    );
  }

  /// The sidebar, beside the app on a wide screen or as the phone's drawer:
  /// the places, the sessions open now and the favorite hosts. [then] runs
  /// after a pick (the drawer closes).
  Widget _sidebar(
    BuildContext context,
    Widget Function(_Destination d, {required bool selected}) icon, {
    required bool expanded,
    required VoidCallback onToggle,
    VoidCallback? then,
  }) {
    final sessions = AppScope.of(context).sessions;
    final settings = AppScope.of(context).settings;
    return NavSidebar(
      expanded: expanded,
      onToggle: onToggle,
      places: <SidebarPlace>[
        for (final d in _destinations)
          SidebarPlace(
            label: d.label(context.l10n),
            icon: ({required bool selected}) => icon(d, selected: selected),
          ),
      ],
      selected: _index,
      onSelect: (i) {
        setState(() {
          _index = i;
          _barHidden = false;
        });
        then?.call();
      },
      sessionsIndex: _sessionsIndex,
      sessions: sessions.sessions,
      selectedSession: _index == _sessionsIndex ? sessions.selectedId : null,
      onOpenSession: (s) {
        sessions.select(s.id);
        setState(() => _index = _sessionsIndex);
        then?.call();
      },
      favorites: <Host>[
        for (final h in AppScope.of(context).hosts.hosts)
          if (h.favorite) h,
      ],
      // The last few connected to, besides the favorites, most recent first.
      recent: !settings.sidebarRecent
          ? const <Host>[]
          : (AppScope.of(context).hosts.hosts
                    .where((h) => !h.favorite && h.lastConnected != null)
                    .toList()
                  ..sort(
                    (a, b) => b.lastConnected!.compareTo(a.lastConnected!),
                  ))
                .take(4)
                .toList(),
      // Wherever the sidebar is open, a phone's menu included.
      tools: !settings.sidebarTools
          ? const <SidebarTool>[]
          : <SidebarTool>[
              SidebarTool(
                Icons.near_me_outlined,
                context.l10n.quickTitle,
                () => _command(AppCommand.quickConnect),
              ),
              SidebarTool(
                Icons.radar,
                context.l10n.hostsFind,
                () => _command(AppCommand.findHosts),
              ),
              SidebarTool(
                Icons.bolt_outlined,
                context.l10n.wakeScreenTitle,
                () => _command(AppCommand.wake),
              ),
              SidebarTool(
                Icons.move_to_inbox_outlined,
                context.l10n.hostsEmptyImport,
                () => _command(AppCommand.importHosts),
              ),
            ],
      onTool: (tool) {
        then?.call();
        tool.run();
      },
      // The host list connects it, as a launcher shortcut does: waking it
      // first where it's asleep, and so on.
      onConnect: (h) {
        setState(() => _index = _hostsIndex);
        HostRequests.instance.add(HostRequestKind.connect, h.id);
        then?.call();
      },
    );
  }

  /// Goes to the hosts, which carry out [command].
  void _command(AppCommand command) {
    setState(() => _index = _hostsIndex);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => appCommands.add(command),
    );
  }

  /// Scrolling a list down puts the bottom bar away; up brings it back.
  /// Only the page's own up-and-down scrolling: a row of chips scrolled
  /// sideways, or a list inside a list, leaves it be.
  bool _onScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n.depth > 1) return false;
    final hide = switch (n.direction) {
      ScrollDirection.reverse => n.metrics.extentAfter > 0,
      ScrollDirection.forward => false,
      ScrollDirection.idle => _barHidden && n.metrics.extentBefore > 0,
    };
    if (hide != _barHidden) setState(() => _barHidden = hide);
    return false;
  }

  /// Opening a session brings the session view forward; closing the last one
  /// goes back to the hosts it came from.
  void _onSessionsChanged() {
    final sessions = _sessions!;
    if (sessions.openedGeneration != _seenGeneration) {
      _seenGeneration = sessions.openedGeneration;
      setState(() => _index = _sessionsIndex);
    } else if (sessions.sessions.isEmpty && _index == _sessionsIndex) {
      setState(() => _index = _hostsIndex);
    } else {
      // The badge on the Sessions destination.
      setState(() {});
    }
  }

  static final _destinations = <_Destination>[
    _Destination(
      label: (l) => l.navHosts,
      icon: Icons.dns_outlined,
      selectedIcon: Icons.dns,
    ),
    _Destination(
      label: (l) => l.navFiles,
      icon: Icons.folder_outlined,
      selectedIcon: Icons.folder,
    ),
    _Destination(
      label: (l) => l.navSessions,
      icon: Icons.layers_outlined,
      selectedIcon: Icons.layers,
    ),
    _Destination(
      label: (l) => l.navSettings,
      icon: Icons.tune_outlined,
      selectedIcon: Icons.tune,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // Keep both screens alive so the host list does not re-probe every time
    // the user glances at settings.
    final count = _sessions?.sessions.length ?? 0;
    final body = PopScope(
      key: _bodyKey,
      // Back from sessions or settings goes to the hosts, not out of the app.
      canPop: _index == _hostsIndex,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // A page open in the Settings pane closes first.
        if (_index == _settingsIndex && popSettingsPane()) return;
        setState(() => _index = _hostsIndex);
      },
      child: Stack(
        children: <Widget>[
          FadeIndexedStack(
            index: _index,
            children: <Widget>[
              const HostsScreen(),
              const FilesHome(),
              // A session opened from a host card grows out of that card.
              LaunchReveal(
                generation: _seenGeneration,
                child: LayoutBuilder(
                  builder: (context, box) => SessionsView(
                    active: _index == _sessionsIndex,
                    compact: box.maxWidth < 720 || _isPhone(context),
                    onShowHosts: () => setState(() => _index = _hostsIndex),
                  ),
                ),
              ),
              const SettingsScreen(),
            ],
          ),
          // Never over a remote desktop; it waits for the hosts or settings.
          if (_index != _sessionsIndex)
            const Positioned.fill(child: UpdateBanner()),
        ],
      ),
    );

    final updateWaiting =
        AppScope.of(context).updates?.updateAvailable ?? false;
    Widget icon(_Destination d, {required bool selected}) {
      final glyph = Icon(selected ? d.selectedIcon : d.icon);
      if (identical(d, _destinations[_settingsIndex]) && updateWaiting) {
        return Badge(smallSize: 8, child: glyph);
      }
      if (!identical(d, _destinations[_sessionsIndex]) || count == 0) {
        return glyph;
      }
      return Badge(label: Text('$count'), child: glyph);
    }

    return CallbackShortcuts(
      bindings: _shortcuts(context),
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        child: _layout(context, body, icon, count),
      ),
    );
  }

  /// The app's keyboard shortcuts. Only outside a session: a remote desktop
  /// or terminal takes every key for the remote, so these never steal one.
  Map<ShortcutActivator, VoidCallback> _shortcuts(BuildContext context) {
    void go(int index, [AppCommand? then]) {
      setState(() => _index = index);
      if (then != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => appCommands.add(then),
        );
      }
    }

    SingleActivator ctrl(LogicalKeyboardKey key, {bool shift = false}) =>
        SingleActivator(key, control: true, shift: shift);
    return <ShortcutActivator, VoidCallback>{
      ctrl(LogicalKeyboardKey.keyK): () => go(_hostsIndex, AppCommand.search),
      ctrl(LogicalKeyboardKey.keyF): () => go(_hostsIndex, AppCommand.search),
      ctrl(LogicalKeyboardKey.keyN): () => go(_hostsIndex, AppCommand.addHost),
      ctrl(LogicalKeyboardKey.comma): () => go(_settingsIndex),
      ctrl(LogicalKeyboardKey.digit1): () => go(0),
      ctrl(LogicalKeyboardKey.digit2): () => go(1),
      ctrl(LogicalKeyboardKey.digit3): () => go(_sessionsIndex),
      ctrl(LogicalKeyboardKey.digit4): () => go(_settingsIndex),
      ctrl(LogicalKeyboardKey.slash): () => showKeyboardShortcuts(context),
      ctrl(LogicalKeyboardKey.keyB): () {
        final settings = AppScope.of(context).settings;
        settings.setSidebarExpanded(!settings.sidebarExpanded);
      },
    };
  }

  Widget _layout(
    BuildContext context,
    Widget body,
    Widget Function(_Destination d, {required bool selected}) icon,
    int count,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Material's medium width: an unfolded foldable or a tablet held
        // upright gets the rail, not a phone's bottom bar.
        final wide = constraints.maxWidth >= 600;
        if (!wide) {
          // A session on a phone gets the whole screen; its tab strip has the
          // way back.
          final immersed = _index == _sessionsIndex && count > 0;
          // The drawer is there in a session too, from ☰ on its tab strip.
          _hasDrawer(true);
          final motion = MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : Tk.medium;
          final settings = AppScope.of(context).settings;
          return Scaffold(
            key: shellScaffoldKey,
            // The sidebar, as a drawer: from ☰, or a swipe in from the edge,
            // though not in a session, where the edge is the remote
            // desktop's and only ☰ opens it.
            drawerEnableOpenDragGesture: !immersed,
            drawer: Drawer(
              width: sidebarWideWidth,
              child: Builder(
                builder: (drawerContext) => _sidebar(
                  context,
                  icon,
                  expanded: true,
                  onToggle: () => Navigator.of(drawerContext).pop(),
                  then: () => Navigator.of(drawerContext).pop(),
                ),
              ),
            ),
            body: NotificationListener<UserScrollNotification>(
              onNotification: _onScroll,
              child: body,
            ),
            bottomNavigationBar: immersed || !settings.showBottomBar
                ? null
                : _HidingBar(
                    hidden: _barHidden,
                    duration: motion,
                    child: NavigationBar(
                      selectedIndex: _index,
                      onDestinationSelected: (i) => setState(() {
                        _index = i;
                        _barHidden = false;
                      }),
                      destinations: <Widget>[
                        for (final d in _destinations)
                          NavigationDestination(
                            icon: icon(d, selected: false),
                            selectedIcon: icon(d, selected: true),
                            label: d.label(context.l10n),
                          ),
                      ],
                    ),
                  ),
          );
        }

        // Full screen belongs to sessions: leaving them leaves it too.
        // Picture-in-picture is the session alone, like full screen.
        final fullScreen =
            FullScreen.instance.value || PictureInPicture.instance.value;
        final inSessions = _index == _sessionsIndex && count > 0;
        if (fullScreen && !inSessions) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            unawaited(FullScreen.instance.set(false));
            unawaited(PictureInPicture.instance.exit());
          });
        }
        if (fullScreen && inSessions) {
          _hasDrawer(false);
          return Scaffold(body: body);
        }
        // A phone on its side is wide enough for the rail, but a session
        // there wants every pixel, as it gets upright.
        if (inSessions && _isPhone(context)) {
          _hasDrawer(false);
          return Scaffold(body: body);
        }

        final settings = AppScope.of(context).settings;
        _hasDrawer(false);
        return Scaffold(
          body: Row(
            children: <Widget>[
              // Always there, as in Fathom: slim or opened out.
              _sidebar(
                context,
                icon,
                expanded: settings.sidebarExpanded,
                onToggle: () =>
                    settings.setSidebarExpanded(!settings.sidebarExpanded),
              ),
              Expanded(child: body),
            ],
          ),
        );
      },
    );
  }
}

class _Destination {
  const _Destination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String Function(AppLocalizations) label;
  final IconData icon;
  final IconData selectedIcon;
}

/// The phone's bottom bar, sliding down out of sight when [hidden] and
/// taking its room with it, so the list gets the whole screen.
class _HidingBar extends StatelessWidget {
  const _HidingBar({
    required this.hidden,
    required this.duration,
    required this.child,
  });

  final bool hidden;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedAlign(
        duration: duration,
        curve: Tk.ease,
        alignment: Alignment.topCenter,
        heightFactor: hidden ? 0 : 1,
        child: child,
      ),
    );
  }
}
