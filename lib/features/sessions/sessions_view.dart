import 'package:periscope/core/theme/ps_icons.g.dart';
import '../server/connected_now.dart';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/platform/picture_in_picture.dart';
import '../../core/platform/full_screen.dart';
import '../../core/theme/tokens.dart';
import '../files/files_screen.dart';
import '../session/remote_session_screen.dart';
import '../terminal/ssh_screen.dart';
import 'session_chrome.dart';
import 'session_manager.dart';
import '../../l10n/l10n.dart';
import '../../app/shell_menu.dart';

/// Every open session, one tab each, all kept alive.
class SessionsView extends StatelessWidget {
  const SessionsView({
    required this.onShowHosts,
    this.active = true,
    this.compact = false,
    super.key,
  });

  /// Whether this view is the one on screen.
  final bool active;

  /// A phone: the tab strip carries the way back to the hosts, since the
  /// bottom bar is hidden while a session is showing.
  final bool compact;

  /// Goes to the host list, for the empty state.
  final VoidCallback onShowHosts;

  @override
  Widget build(BuildContext context) {
    final manager = AppScope.of(context).sessions;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        manager,
        FullScreen.instance,
        PictureInPicture.instance,
      ]),
      builder: (context, _) {
        final sessions = manager.sessions;
        if (sessions.isEmpty) return _Empty(onShowHosts: onShowHosts);
        return SessionChrome(
          active: active,
          child: _body(context, manager, sessions),
        );
      },
    );
  }

  Widget _body(
    BuildContext context,
    SessionManager manager,
    List<OpenSession> sessions,
  ) {
    {
      final selected = manager.selectedId;
      final index = sessions
          .indexWhere((s) => s.id == selected)
          .clamp(0, sessions.length - 1);
      return Column(
        children: <Widget>[
          // Full screen is the desktop and nothing else; the session's own
          // toolbar still offers the way out. So is picture-in-picture.
          if (!FullScreen.instance.value && !PictureInPicture.instance.value)
            _TabStrip(
              sessions: sessions,
              selectedId: selected,
              manager: manager,
              onHome: compact ? onShowHosts : null,
            ),
          Expanded(
            // The strip above has taken the status bar inset; the session's
            // own app bar must not add it a second time.
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: IndexedStack(
                index: index,
                children: <Widget>[
                  for (final s in sessions)
                    KeyedSubtree(
                      key: ValueKey<String>(s.id),
                      child: _SessionSlot(
                        session: s,
                        // On screen only while this view is too: behind the
                        // host list, a session mustn't take keys or offer
                        // picture-in-picture (which would shrink the host list).
                        selected: active && s.id == selected,
                        onClose: () => requestCloseSession(context, s),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    }
  }
}

class _SessionSlot extends StatelessWidget {
  const _SessionSlot({
    required this.session,
    required this.selected,
    required this.onClose,
  });

  final OpenSession session;
  final bool selected;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final Widget screen = switch (session.kind) {
      SessionKind.desktop => RemoteSessionScreen(
        host: session.host,
        passwordOverride: session.password,
        startInFiles: session.filesFirst,
      ),
      SessionKind.terminal => SshScreen(host: session.host),
      SessionKind.files => FilesScreen(
        host: session.host,
        initialPath: session.path,
        pathRequest: session.pathRequest,
      ),
    };
    // A tab in the background keeps running but must not take keystrokes or
    // spend frames animating something nobody can see.
    return SessionFrame(
      onClose: onClose,
      selected: selected,
      child: TickerMode(
        enabled: selected,
        child: ExcludeFocus(excluding: !selected, child: screen),
      ),
    );
  }
}

class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.sessions,
    required this.selectedId,
    required this.manager,
    this.onHome,
  });

  /// Shown as a leading button when set.
  final VoidCallback? onHome;

  final List<OpenSession> sessions;
  final String? selectedId;
  final SessionManager manager;

  static IconData _icon(SessionKind kind) => switch (kind) {
    SessionKind.desktop => PsIcons.monitor,
    SessionKind.terminal => PsIcons.terminalWindow,
    SessionKind.files => PsIcons.folder,
  };

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Material(
      color: c.canvas,
      child: SafeArea(
        bottom: false,
        child: Container(
          height: 40,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Tk.s2),
            children: <Widget>[
              // On a phone: ☰ opens the sidebar, with Hosts, the other
              // places and the open sessions, as on every other screen.
              // Where there's no drawer (a phone on its side, full screen),
              // a way back to Hosts instead.
              if (onHome != null)
                ValueListenableBuilder<bool>(
                  valueListenable: shellHasDrawer,
                  builder: (context, drawer, _) => drawer
                      ? const ShellMenuButton(compact: true)
                      : IconButton(
                          tooltip: context.l10n.navHosts,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            PsIcons.monitor,
                            size: 20,
                          ),
                          onPressed: onHome,
                        ),
                ),
              for (final s in sessions)
                _Tab(
                  icon: _icon(s.kind),
                  label: s.host.label,
                  selected: s.id == selectedId,
                  onTap: () => manager.select(s.id),
                  onClose: () => requestCloseSession(context, s),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.onClose,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final fg = selected ? c.textPrimary : c.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
      // Middle click closes, as in every browser.
      child: GestureDetector(
        onTertiaryTapUp: (_) => onClose(),
        child: Material(
          color: selected ? c.surfaceRaised : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Tk.radiusSm),
            side: BorderSide(
              color: selected ? c.borderStrong : Colors.transparent,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(Tk.radiusSm),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.only(left: Tk.s2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(icon, size: 15, color: selected ? c.accent : fg),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: fg),
                    ),
                  ),
                  IconButton(
                    tooltip: context.l10n.commonClose,
                    visualDensity: VisualDensity.compact,
                    iconSize: 14,
                    icon: Icon(PsIcons.x, color: fg),
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onShowHosts});

  final VoidCallback onShowHosts;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Tk.s6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(PsIcons.stack, size: 40, color: c.textFaint),
            const SizedBox(height: Tk.s3),
            Text(context.l10n.sessionsEmptyTitle, style: t.titleMedium),
            const SizedBox(height: Tk.s2),
            Text(
              context.l10n.sessionsEmptyBody,
              textAlign: TextAlign.center,
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: Tk.s4),
            FilledButton.tonal(
              onPressed: onShowHosts,
              child: Text(context.l10n.sessionsGoToHosts),
            ),
            const ConnectedNow(),
          ],
        ),
      ),
    );
  }
}
