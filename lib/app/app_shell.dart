import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_commands.dart';
import 'keyboard_shortcuts.dart';

import '../core/platform/full_screen.dart';
import '../core/theme/tokens.dart';
import '../core/widgets/launch_reveal.dart';
import '../core/widgets/motion.dart';
import '../features/files/files_home.dart';
import '../features/hosts/ui/hosts_screen.dart';
import '../features/sessions/session_manager.dart';
import '../features/sessions/sessions_view.dart';
import 'app_scope.dart';
import '../features/settings/settings_screen.dart';
import '../features/updates/update_banner.dart';
import '../features/updates/update_controller.dart';
import '../l10n/l10n.dart';
import '../features/import/incoming_files.dart';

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
  SessionManager? _sessions;

  /// Watched for the dot on Settings when an update is waiting.
  UpdateController? _updates;
  int _seenGeneration = 0;

  /// The screens, kept by identity across layouts. Rotating a phone crosses
  /// the width where the bottom bar gives way to a rail, which puts the body
  /// somewhere else in the tree; without this key Flutter would rebuild it
  /// from scratch there, and every open session would reconnect.
  final GlobalKey _bodyKey = GlobalKey();

  static const int _hostsIndex = 0;

  /// A phone in either orientation, as opposed to a tablet or a window.
  static bool _isPhone(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide < 600;
  static const int _sessionsIndex = 2;
  static const int _settingsIndex = 3;

  @override
  void initState() {
    super.initState();
    FullScreen.instance.addListener(_rebuild);
    IncomingFiles(() => context).start();
  }

  void _rebuild() => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final updates = AppScope.of(context).updates;
    if (!identical(updates, _updates)) {
      _updates?.removeListener(_rebuild);
      _updates = updates?..addListener(_rebuild);
    }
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
    _updates?.removeListener(_rebuild);
    _sessions?.removeListener(_onSessionsChanged);
    super.dispose();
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
        if (!didPop) setState(() => _index = _hostsIndex);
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
      child: Focus(autofocus: true, child: _layout(context, body, icon, count)),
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
          return Scaffold(
            body: body,
            bottomNavigationBar: immersed
                ? null
                : NavigationBar(
                    selectedIndex: _index,
                    onDestinationSelected: (i) => setState(() => _index = i),
                    destinations: <Widget>[
                      for (final d in _destinations)
                        NavigationDestination(
                          icon: icon(d, selected: false),
                          selectedIcon: icon(d, selected: true),
                          label: d.label(context.l10n),
                        ),
                    ],
                  ),
          );
        }

        // Full screen belongs to sessions: leaving them leaves it too.
        final fullScreen = FullScreen.instance.value;
        final inSessions = _index == _sessionsIndex && count > 0;
        if (fullScreen && !inSessions) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => FullScreen.instance.set(false),
          );
        }
        if (fullScreen && inSessions) return Scaffold(body: body);
        // A phone on its side is wide enough for the rail, but a session
        // there wants every pixel, as it gets upright.
        if (inSessions && _isPhone(context)) return Scaffold(body: body);

        return Scaffold(
          body: Row(
            children: <Widget>[
              NavigationRail(
                selectedIndex: _index,
                onDestinationSelected: (i) => setState(() => _index = i),
                labelType: NavigationRailLabelType.all,
                groupAlignment: -0.9,
                destinations: <NavigationRailDestination>[
                  for (final d in _destinations)
                    NavigationRailDestination(
                      icon: icon(d, selected: false),
                      selectedIcon: icon(d, selected: true),
                      label: Text(d.label(context.l10n)),
                      padding: const EdgeInsets.symmetric(vertical: Tk.s1),
                    ),
                ],
              ),
              // Starts below the window's own title bar (and a status
              // bar), rather than running up through its title.
              Padding(
                padding: EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top,
                ),
                child: const VerticalDivider(width: 1),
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
