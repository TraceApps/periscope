import 'package:periscope/core/theme/ps_icons.g.dart';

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
import 'sessions_overview.dart';
import '../../l10n/l10n.dart';

/// Sessions: the list of them (yours, then everyone's on the server) and
/// every open session, one tab each, all kept alive.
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
        if (sessions.isEmpty) {
          return SessionsOverview(active: active, onShowHosts: onShowHosts);
        }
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
      final overview = manager.overview;
      // The list first, then the sessions.
      final index = overview
          ? 0
          : sessions
                    .indexWhere((s) => s.id == selected)
                    .clamp(0, sessions.length - 1) +
                1;
      return Column(
        children: <Widget>[
          // Full screen is the desktop and nothing else; the session's own
          // toolbar still offers the way out. So is picture-in-picture.
          if (!FullScreen.instance.value && !PictureInPicture.instance.value)
            _TabStrip(
              sessions: sessions,
              selectedId: overview ? null : selected,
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
                  SessionsOverview(
                    active: active && overview,
                    onShowHosts: onShowHosts,
                    title: false,
                  ),
                  for (final s in sessions)
                    KeyedSubtree(
                      key: ValueKey<String>(s.id),
                      child: _SessionSlot(
                        session: s,
                        // On screen only while this view is too: behind the
                        // host list, a session mustn't take keys or offer
                        // picture-in-picture (which would shrink the host list).
                        selected: active && !overview && s.id == selected,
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
    SessionKind.desktop => PsIcons.screencast,
    SessionKind.terminal => PsIcons.terminal,
    SessionKind.files => PsIcons.folderOpen,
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
              // On a phone, the way back to the computers (the tabs are
              // put away in a session).
              if (onHome != null)
                IconButton(
                  tooltip: context.l10n.navHosts,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(PsIcons.monitor, size: 20),
                  onPressed: onHome,
                ),
              // The list of them, first, as a browser's first tab.
              _Tab(
                icon: PsIcons.stack,
                label: context.l10n.navSessions,
                selected: selectedId == null,
                onTap: manager.showOverview,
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
    this.onClose,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Its x, and a middle click; the list of sessions has neither.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final fg = selected ? c.textPrimary : c.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
      // Middle click closes, as in every browser.
      child: GestureDetector(
        onTertiaryTapUp: onClose == null ? null : (_) => onClose!(),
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
              padding: EdgeInsets.only(
                left: Tk.s2,
                right: onClose == null ? Tk.s3 : 0,
              ),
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
                  if (onClose case final close?)
                    IconButton(
                      tooltip: context.l10n.commonClose,
                      visualDensity: VisualDensity.compact,
                      iconSize: 14,
                      icon: Icon(PsIcons.x, color: fg),
                      onPressed: close,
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
