import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/platform/picture_in_picture.dart';
import '../../core/platform/full_screen.dart';
import '../files/files_screen.dart';
import '../session/remote_session_screen.dart';
import '../terminal/ssh_screen.dart';
import 'session_chrome.dart';
import 'session_manager.dart';
import 'sessions_overview.dart';
import 'tab_strip.dart';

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
            SessionTabStrip(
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
