import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'app_commands.dart';
import 'keyboard_shortcuts.dart';
import 'sidebar.dart';

import '../core/platform/picture_in_picture.dart';
import '../core/platform/full_screen.dart';
import '../core/theme/tokens.dart';
import '../core/widgets/launch_reveal.dart';
import '../core/widgets/motion.dart';
import '../features/command/command_bar.dart';
import '../features/command/command_query.dart';
import '../features/files/files_home.dart';
import '../features/hosts/model/host.dart';
import '../features/hosts/ui/hosts_screen.dart';
import '../features/sessions/session_manager.dart';
import '../features/sessions/sessions_view.dart';
import 'app_scope.dart';
import '../features/settings/settings_screen.dart';
import '../features/server/account_place.dart';
import '../features/server/manage/activity_screen.dart';
import '../features/server/manage/admin_screen.dart';
import '../features/server/manage/deploy_screen.dart';
import '../features/server/manage/people_screen.dart';
import '../features/server/server_settings.dart';
import 'you_screen.dart';
import '../features/updates/update_banner.dart';
import '../features/updates/update_controller.dart';
import '../l10n/l10n.dart';
import '../features/import/incoming_files.dart';
import '../features/shortcuts/launcher_shortcuts.dart';
import 'place_back.dart';
import '../core/widgets/person_avatar.dart';
import '../core/widgets/toast.dart';

/// The app's places, in order: the ones everyone has, the admin ones, and
/// the ones under you (the avatar's menu, or the phone's You tab).
enum Place {
  computers,
  sessions,
  files,
  activity,
  people,
  deploy,
  server,
  account,
  settings,
  you,
}

/// Top-level navigation, the same as the web console's: Computers, Sessions
/// and Files; for an admin signed in to a server, Activity, People, Deploy
/// and Server; and under you, Account, Settings and Sign Out.
///
/// A sidebar on anything desk-sized and four tabs on a phone (the last, You,
/// lists the rest). The breakpoint is width rather than platform, so a
/// resized desktop window and a tablet both behave sensibly.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  Place _place = Place.computers;

  /// Places opened so far: a place is built the first time it's visited
  /// (an admin's lists load then, not all at startup), and kept after.
  final Set<Place> _visited = <Place>{Place.computers};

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

  /// Beside the sidebar, the pages a place opens (a person, a computer, a
  /// server section) open in their own navigator, so the sidebar stays on
  /// screen, as the web console's does. A phone's open over everything.
  final GlobalKey<NavigatorState> _pagesKey = GlobalKey<NavigatorState>();

  /// Lays the shell out again once the last page opened beside the sidebar
  /// closes: on a narrow window it was shown over the tabs.
  late final NavigatorObserver _pagesWatch = _PagesWatch(() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  });

  /// The sidebar opened out on a window too narrow for it to be by default
  /// (under [_roomyWidth]): for now, not kept.
  bool _narrowOpen = false;

  /// From this window width the sidebar is opened out unless it's been
  /// closed; under it, slim unless it's opened for now.
  static const double _roomyWidth = 1100;

  /// Holds focus when nothing inside does, so the app's shortcuts hear keys.
  final FocusNode _focus = FocusNode(debugLabel: 'AppShell');

  /// A phone in either orientation, as opposed to a tablet or a window.
  static bool _isPhone(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide < 600;

  /// The phone's four tabs; the other places are under You.
  static const _tabs = <Place>[
    Place.computers,
    Place.sessions,
    Place.files,
    Place.you,
  ];

  /// Too narrow for the sidebar: the four tabs.
  static bool _narrow(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 600;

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
    final sources = Listenable.merge(<Listenable>[
      scope.settings,
      scope.hosts,
      ?scope.server,
    ]);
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

  void _go(Place place) {
    // A page opened from the place before (a person, a computer) closes.
    _pagesKey.currentState?.popUntil((r) => r.isFirst);
    setState(() {
      _place = place;
      _visited.add(place);
      _barHidden = false;
    });
  }

  /// Whether the sidebar is opened out at this window width.
  bool _sidebarOpen(double width) {
    return width >= _roomyWidth
        ? AppScope.of(context).settings.sidebarExpanded
        : _narrowOpen;
  }

  void _toggleSidebar(double width) {
    if (width >= _roomyWidth) {
      final settings = AppScope.of(context).settings;
      unawaited(settings.setSidebarExpanded(!settings.sidebarExpanded));
    } else {
      setState(() => _narrowOpen = !_narrowOpen);
    }
  }

  /// Admin places, for an admin signed in to a server.
  bool get _admin {
    final server = AppScope.of(context).server;
    return server != null && server.signedIn && server.role == 'admin';
  }

  /// The places along the sidebar: everyone's, then an admin's.
  List<Place> get _sidebarPlaces => <Place>[
    Place.computers,
    Place.sessions,
    Place.files,
    if (_admin) ...<Place>[
      Place.activity,
      Place.people,
      Place.deploy,
      Place.server,
    ],
  ];

  String _label(Place p, AppLocalizations l) => switch (p) {
    Place.computers => l.navHosts,
    Place.sessions => l.navSessions,
    Place.files => l.navFiles,
    Place.activity => l.manageActivity,
    Place.people => l.managePeople,
    Place.deploy => l.manageDeploy,
    Place.server => l.navServer,
    Place.account => l.manageAccount,
    Place.settings => l.navSettings,
    Place.you => l.navYou,
  };

  static (IconData, IconData) _icons(Place p) => switch (p) {
    Place.computers => (PsIcons.monitor, PsIcons.monitorFill),
    Place.sessions => (PsIcons.stack, PsIcons.stackFill),
    Place.files => (PsIcons.folderOpen, PsIcons.folderOpenFill),
    Place.activity => (
      PsIcons.clockCounterClockwise,
      PsIcons.clockCounterClockwise,
    ),
    Place.people => (PsIcons.users, PsIcons.users),
    Place.deploy => (PsIcons.rocketLaunch, PsIcons.rocketLaunch),
    Place.server => (PsIcons.hardDrives, PsIcons.hardDrives),
    Place.account => (PsIcons.user, PsIcons.user),
    Place.settings => (PsIcons.gear, PsIcons.gearFill),
    Place.you => (PsIcons.userCircle, PsIcons.userCircle),
  };

  /// The command bar's places, and adding a host: every one with nothing
  /// typed, those whose name starts a word of it otherwise (none once a
  /// verb is typed: that's for a computer).
  List<CommandEntry> _placeEntries(BuildContext context, String query) {
    final l = context.l10n;
    final (:verb, :rest, :said) = parseCommand(query);
    if (said) return const <CommandEntry>[];
    bool fits(String label) =>
        rest.isEmpty ||
        foldCommand(label)
            .split(RegExp(r'[^a-z0-9]+'))
            .any((w) => w.startsWith(rest)) ||
        foldCommand(label).startsWith(rest);
    return <CommandEntry>[
      for (final p in <Place>[
        ..._sidebarPlaces,
        if (AppScope.of(context).server?.signedIn ?? false) Place.account,
        Place.settings,
      ])
        if (fits(_label(p, l)))
          CommandEntry(
            icon: _icons(p).$1,
            title: _label(p, l),
            section: l.commandBarGoTo,
            run: () => _go(p),
          ),
      if (fits(l.hostsAdd))
        CommandEntry(
          icon: PsIcons.plus,
          title: l.hostsAdd,
          section: l.commandBarGoTo,
          run: () {
            _go(Place.computers);
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => appCommands.add(AppCommand.addHost),
            );
          },
        ),
    ];
  }

  /// The sidebar beside the app on a wide screen: the places, the sessions
  /// open now and the favorite hosts, and you at the bottom.
  Widget _sidebar(
    BuildContext context,
    Widget Function(Place p, {required bool selected}) icon, {
    required bool expanded,
    required VoidCallback onToggle,
  }) {
    final sessions = AppScope.of(context).sessions;
    final settings = AppScope.of(context).settings;
    final places = _sidebarPlaces;
    final selected = places.indexOf(_place);
    return NavSidebar(
      expanded: expanded,
      onToggle: onToggle,
      places: <SidebarPlace>[
        for (final p in places)
          SidebarPlace(
            label: _label(p, context.l10n),
            icon: ({required bool selected}) => icon(p, selected: selected),
          ),
      ],
      adminStart: _admin ? places.indexOf(Place.activity) : null,
      selected: selected,
      onSelect: (i) => _go(places[i]),
      sessionsIndex: places.indexOf(Place.sessions),
      sessions: sessions.sessions,
      selectedSession: _place == Place.sessions ? sessions.selectedId : null,
      onOpenSession: (s) {
        sessions.select(s.id);
        _go(Place.sessions);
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
      // The host list connects it, as a launcher shortcut does: waking it
      // first where it's asleep, and so on.
      onConnect: (h) {
        _go(Place.computers);
        HostRequests.instance.add(HostRequestKind.connect, h.id);
      },
      footer: _You(
        expanded: expanded,
        selected: _place == Place.account,
        settingsSelected: _place == Place.settings,
        onAccount: () => _go(Place.account),
        onSettings: () => _go(Place.settings),
        onShortcuts: () => unawaited(showKeyboardShortcuts(context)),
      ),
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
  /// goes back to the computers it came from.
  void _onSessionsChanged() {
    final sessions = _sessions!;
    if (sessions.openedGeneration != _seenGeneration) {
      _seenGeneration = sessions.openedGeneration;
      _go(Place.sessions);
      // And whatever is over the shell (a page pushed over it) gives way,
      // so Connect always lands in the session. After the frame: a dialog
      // that opened it closes itself first.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).popUntil((route) => route.isFirst);
        _pagesKey.currentState?.popUntil((route) => route.isFirst);
      });
    } else if (sessions.sessions.isEmpty &&
        _place == Place.sessions &&
        !_onSessionsList) {
      // The last one closed from inside it: back where it was opened.
      _go(Place.computers);
    } else {
      // The badge on Sessions.
      setState(() {});
    }
    _onSessionsList = sessions.overview;
  }

  /// Whether Sessions was showing its list as it last changed: one ended
  /// from there leaves you there.
  bool _onSessionsList = true;

  /// A place's page, built once it's been visited. One the phone's tabs
  /// leave out gets a way back to You there.
  Widget _page(BuildContext context, Place p) {
    if (!_visited.contains(p)) return const SizedBox.shrink();
    if (_tabs.contains(p)) return _placePage(context, p);
    return Builder(
      builder: (context) => PlaceBack(
        onBack: _narrow(context) ? () => _go(Place.you) : null,
        child: _placePage(context, p),
      ),
    );
  }

  Widget _placePage(BuildContext context, Place p) {
    return switch (p) {
      Place.computers => HostsScreen(onShowDeploy: () => _go(Place.deploy)),
      Place.files => const FilesHome(),
      // A session opened from a host card grows out of that card.
      Place.sessions => LaunchReveal(
        generation: _seenGeneration,
        child: LayoutBuilder(
          builder: (context, box) => SessionsView(
            active: _place == Place.sessions,
            compact: box.maxWidth < 720 || _isPhone(context),
            onShowHosts: () => _go(Place.computers),
          ),
        ),
      ),
      Place.activity =>
        _admin ? const ActivityScreen() : const SizedBox.shrink(),
      Place.people => _admin ? const PeopleScreen() : const SizedBox.shrink(),
      Place.deploy => _admin ? const DeployScreen() : const SizedBox.shrink(),
      Place.server =>
        _admin ? const ServerAdminScreen() : const SizedBox.shrink(),
      Place.account => const AccountPlace(),
      Place.settings => const SettingsScreen(),
      Place.you => YouScreen(
        admin: <(String, IconData, VoidCallback)>[
          if (_admin)
            for (final a in <Place>[
              Place.activity,
              Place.people,
              Place.deploy,
              Place.server,
            ])
              (_label(a, context.l10n), _icons(a).$1, () => _go(a)),
        ],
        onAccount: () => _go(Place.account),
        onSettings: () => _go(Place.settings),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    // A place no longer there (signed out, no longer an admin): Computers.
    if (!_admin &&
        const <Place>[
          Place.activity,
          Place.people,
          Place.deploy,
          Place.server,
        ].contains(_place)) {
      _place = Place.computers;
    }
    final count = _sessions?.sessions.length ?? 0;
    // Settings' search can go to Account, wherever it's shown.
    final body = AccountLink(
      onOpen: () => _go(Place.account),
      child: PopScope(
        key: _bodyKey,
        // Back from anywhere goes to the computers, not out of the app.
        canPop: _place == Place.computers,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          // A page open in the Settings pane closes first.
          if (_place == Place.settings && popSettingsPane()) return;
          // From a place under You on a phone, back to You.
          if (!_tabs.contains(_place) && _narrow(context)) {
            _go(Place.you);
            return;
          }
          _go(Place.computers);
        },
        child: Stack(
          children: <Widget>[
            FadeIndexedStack(
              index: _place.index,
              children: <Widget>[
                for (final p in Place.values) _page(context, p),
              ],
            ),
            // Never over a remote desktop; it waits for another place.
            if (_place != Place.sessions)
              const Positioned.fill(child: UpdateBanner()),
          ],
        ),
      ),
    );

    final updateWaiting =
        AppScope.of(context).updates?.updateAvailable ?? false;
    final server = AppScope.of(context).server;
    Widget icon(Place p, {required bool selected}) {
      final (plain, filled) = _icons(p);
      Widget glyph = Icon(selected ? filled : plain);
      // You, signed in: your photo (or initial), as the web console's tab.
      if (p == Place.you && (server?.signedIn ?? false)) {
        glyph = PersonAvatar(
          name: server!.accountName ?? server.username ?? '',
          id: server.accountId,
          picture: server.accountPicture,
          radius: 12,
        );
      }
      if ((p == Place.settings || p == Place.you) && updateWaiting) {
        return Badge(smallSize: 8, child: glyph);
      }
      if (p != Place.sessions || count == 0) return glyph;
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
    void go(Place place, [AppCommand? then]) {
      _go(place);
      if (then != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => appCommands.add(then),
        );
      }
    }

    SingleActivator ctrl(LogicalKeyboardKey key, {bool shift = false}) =>
        SingleActivator(key, control: true, shift: shift);
    return <ShortcutActivator, VoidCallback>{
      ctrl(LogicalKeyboardKey.keyK): () =>
          openCommandBar(context, places: (q) => _placeEntries(context, q)),
      ctrl(LogicalKeyboardKey.keyF): () =>
          go(Place.computers, AppCommand.search),
      ctrl(LogicalKeyboardKey.keyN): () =>
          go(Place.computers, AppCommand.addHost),
      ctrl(LogicalKeyboardKey.comma): () => go(Place.settings),
      ctrl(LogicalKeyboardKey.digit1): () => go(Place.computers),
      ctrl(LogicalKeyboardKey.digit2): () => go(Place.sessions),
      ctrl(LogicalKeyboardKey.digit3): () => go(Place.files),
      ctrl(LogicalKeyboardKey.slash): () => showKeyboardShortcuts(context),
      ctrl(LogicalKeyboardKey.keyB): () =>
          _toggleSidebar(MediaQuery.sizeOf(context).width),
    };
  }

  Widget _layout(
    BuildContext context,
    Widget body,
    Widget Function(Place p, {required bool selected}) icon,
    int count,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Material's medium width: an unfolded foldable or a tablet held
        // upright gets the sidebar, not a phone's tabs.
        final wide = constraints.maxWidth >= 600;
        // A page opened beside the sidebar, and the window narrowed past it
        // (a foldable folded, a window made narrower): it stays open, over
        // everything as a phone's page, until it's closed (_PagesWatch).
        if (!wide && (_pagesKey.currentState?.canPop() ?? false)) {
          toastStart.value = 0;
          return Scaffold(body: _pages(body));
        }
        if (!wide) {
          toastStart.value = 0;
          // A session on a phone gets the whole screen; its tab strip has the
          // way back.
          final immersed = _place == Place.sessions && count > 0;
          final motion = MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : Tk.move;
          // Four tabs: Computers, Sessions, Files and You (the rest).
          const tabs = _tabs;
          final tab = tabs.contains(_place) ? tabs.indexOf(_place) : 3;
          return Scaffold(
            body: NotificationListener<UserScrollNotification>(
              onNotification: _onScroll,
              child: body,
            ),
            bottomNavigationBar: immersed
                ? null
                : _HidingBar(
                    hidden: _barHidden,
                    duration: motion,
                    child: NavigationBar(
                      // Its pill moves at once, as the web console's.
                      animationDuration: Duration.zero,
                      selectedIndex: tab,
                      onDestinationSelected: (i) => _go(tabs[i]),
                      destinations: <Widget>[
                        for (final p in tabs)
                          NavigationDestination(
                            icon: icon(p, selected: false),
                            selectedIcon: icon(p, selected: true),
                            label: _label(p, context.l10n),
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
        final inSessions = _place == Place.sessions && count > 0;
        if (fullScreen && !inSessions) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            unawaited(FullScreen.instance.set(false));
            unawaited(PictureInPicture.instance.exit());
          });
        }
        final pages = _pages(body);
        if (fullScreen && inSessions) {
          toastStart.value = 0;
          return Scaffold(body: pages);
        }
        // A phone on its side is wide enough for the sidebar, but a session
        // there wants every pixel, as it gets upright.
        if (inSessions && _isPhone(context)) {
          toastStart.value = 0;
          return Scaffold(body: pages);
        }
        // You is the phone's: wider, it's the avatar's menu.
        if (_place == Place.you) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _place == Place.you) _go(Place.account);
          });
        }

        final width = constraints.maxWidth;
        final open = _sidebarOpen(width);
        toastStart.value = open ? sidebarWideWidth : sidebarSlimWidth;
        return Scaffold(
          body: Row(
            children: <Widget>[
              // Always there: slim or opened out.
              _sidebar(
                context,
                icon,
                expanded: open,
                onToggle: () => _toggleSidebar(width),
              ),
              Expanded(child: pages),
            ],
          ),
        );
      },
    );
  }
}

/// The places, and over them the pages they open, beside the sidebar: the
/// system back closes such a page first.
extension on _AppShellState {
  Widget _pages(Widget body) => NavigatorPopHandler(
    onPopWithResult: (_) => _pagesKey.currentState?.maybePop(),
    child: Navigator(
      key: _pagesKey,
      observers: <NavigatorObserver>[_pagesWatch],
      pages: <Page<Object?>>[
        MaterialPage<void>(key: const ValueKey<String>('places'), child: body),
      ],
      onDidRemovePage: (_) {},
    ),
  );
}

/// You, at the bottom of the sidebar: your name and role (or You, not
/// signed in, as a phone's tab names it), and a menu with Account, Settings, Keyboard Shortcuts and
/// Sign Out, as the web console's.
class _You extends StatelessWidget {
  const _You({
    required this.expanded,
    required this.selected,
    required this.settingsSelected,
    required this.onAccount,
    required this.onSettings,
    required this.onShortcuts,
  });

  final bool expanded;
  final bool selected;

  /// Settings is open: its button beside you is lit.
  final bool settingsSelected;
  final VoidCallback onAccount;
  final VoidCallback onSettings;
  final VoidCallback onShortcuts;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final server = AppScope.of(context).server;
    final signedIn = server?.signedIn ?? false;
    final name = signedIn
        ? (server!.accountName ?? server.username ?? '')
        : l.navYou;
    final avatar = signedIn
        ? PersonAvatar(
            name: name,
            id: server!.accountId,
            picture: server.accountPicture,
            radius: 18,
          )
        : CircleAvatar(
            radius: 18,
            backgroundColor: c.surfaceHigh,
            child: Icon(PsIcons.userCircle, size: 18, color: c.textSecondary),
          );
    final chip = MenuAnchor(
      alignmentOffset: const Offset(0, -Tk.s2),
      menuChildren: <Widget>[
        MenuItemButton(
          leadingIcon: Icon(signedIn ? PsIcons.user : PsIcons.signIn, size: 18),
          onPressed: onAccount,
          child: Text(signedIn ? l.manageAccount : l.navSignIn),
        ),
        MenuItemButton(
          leadingIcon: const Icon(PsIcons.gear, size: 18),
          onPressed: onSettings,
          child: Text(l.navSettings),
        ),
        MenuItemButton(
          leadingIcon: const Icon(PsIcons.command, size: 18),
          onPressed: onShortcuts,
          child: Text(l.shortcutsTitle),
        ),
        if (signedIn) ...<Widget>[
          const Divider(height: Tk.s3),
          MenuItemButton(
            leadingIcon: const Icon(PsIcons.signOut, size: 18),
            onPressed: () => confirmServerSignOut(context, server!),
            child: Text(l.serverSignOut),
          ),
        ],
      ],
      builder: (context, menu, _) => Tooltip(
        message: expanded ? '' : name,
        child: InkWell(
          borderRadius: BorderRadius.circular(Tk.radius),
          onTap: () => menu.isOpen ? menu.close() : menu.open(),
          child: Container(
            height: expanded ? 48 : 56,
            padding: EdgeInsets.symmetric(horizontal: expanded ? Tk.s1 : 0),
            // Open, the card is around you and the gear together (below);
            // slim, you are the card.
            decoration: expanded
                ? null
                : BoxDecoration(
                    color: selected ? c.accentMuted : c.surfaceRaised,
                    borderRadius: BorderRadius.circular(Tk.radius),
                    border: Border.all(color: selected ? c.accent : c.border),
                  ),
            child: expanded
                ? Row(
                    children: <Widget>[
                      avatar,
                      const SizedBox(width: Tk.s3),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.titleSmall,
                            ),
                            Text(
                              !signedIn
                                  ? l.serverNotSignedIn
                                  : server!.role == 'admin'
                                  ? l.peopleRoleAdmin
                                  : l.peopleRoleMember,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : Center(child: avatar),
          ),
        ),
      ),
    );
    // Settings, one click away beside you (TeamViewer's and Parsec's are in
    // the sidebar too), as in the web console; still in the menu. The dot of
    // an update waiting is on it.
    final updateWaiting =
        AppScope.of(context).updates?.updateAvailable ?? false;
    final gear = IconButton(
      tooltip: '${l.navSettings} (Ctrl+,)',
      isSelected: settingsSelected,
      style: IconButton.styleFrom(
        foregroundColor: c.textSecondary,
        backgroundColor: settingsSelected ? c.accentMuted : null,
      ),
      icon: Badge(
        isLabelVisible: updateWaiting,
        smallSize: 8,
        child: Icon(
          settingsSelected ? PsIcons.gearFill : PsIcons.gear,
          color: settingsSelected ? c.accent : null,
        ),
      ),
      onPressed: onSettings,
    );
    return expanded
        // One card around you and the gear, as the web console's.
        ? Container(
            padding: const EdgeInsets.symmetric(
              horizontal: Tk.s2,
              vertical: Tk.s1,
            ),
            decoration: BoxDecoration(
              color: c.surfaceRaised,
              borderRadius: BorderRadius.circular(Tk.radius),
              border: Border.all(color: selected ? c.accent : c.border),
            ),
            child: Row(
              children: <Widget>[
                Expanded(child: chip),
                const SizedBox(width: Tk.s1),
                gear,
              ],
            ),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              chip,
              const SizedBox(height: Tk.s1),
              gear,
            ],
          );
  }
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

/// Says when a page closes in the shell's own navigator.
class _PagesWatch extends NavigatorObserver {
  _PagesWatch(this.onClosed);
  final VoidCallback onClosed;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onClosed();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onClosed();
}
