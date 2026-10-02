import 'package:flutter/material.dart';

import '../../app/app_scope.dart';

import '../hosts/model/host.dart';
import '../../l10n/l10n.dart';

/// What an open tab is showing.
enum SessionKind { desktop, terminal, files }

@immutable
class OpenSession {
  const OpenSession({
    required this.id,
    required this.host,
    required this.kind,
    this.password,
    this.path,
    this.pathRequest = 0,
    this.filesFirst = false,
  });

  final String id;
  final Host host;
  final SessionKind kind;

  /// For a files tab: the folder to show. [pathRequest] changes with every
  /// request, so asking for the same folder again still goes there.
  final String? path;
  final int pathRequest;

  /// A password given for this session only (Quick Connect); saved hosts
  /// keep theirs in the keychain instead.
  final String? password;

  /// A desktop session opened from Files: it shows the computer's files as
  /// soon as it has connected.
  final bool filesFirst;
}

/// The sessions open at once, as tabs.
///
/// A session lives until its tab is closed, not until its screen is left, so
/// switching to the host list to start a second one does not end the first.
class SessionManager extends ChangeNotifier {
  final List<OpenSession> _sessions = <OpenSession>[];
  String? _selectedId;
  int _counter = 0;

  /// Bumped whenever a session is opened, so the shell knows to bring the
  /// session view forward.
  int openedGeneration = 0;

  List<OpenSession> get sessions => List<OpenSession>.unmodifiable(_sessions);
  String? get selectedId => _selectedId;

  OpenSession? get selected =>
      _sessions.where((s) => s.id == _selectedId).firstOrNull;

  /// Opens [host] as [kind], or brings forward the tab already showing it:
  /// two terminals to one host are rarely wanted, and a second desktop view of
  /// the same machine never is.
  ///
  /// [path] opens a files tab at that folder, and moves one already open
  /// there.
  OpenSession open(
    Host host,
    SessionKind kind, {
    String? password,
    String? path,
    bool filesFirst = false,
  }) {
    final existing = _sessions
        .where((s) => s.host.id == host.id && s.kind == kind)
        .firstOrNull;
    // A tab opened before the host was edited still points where the host
    // used to: it gives way to a fresh one rather than being brought back.
    if (existing != null && !sameConnection(existing.host, host)) {
      final fresh = OpenSession(
        id: 's${++_counter}',
        host: host,
        kind: kind,
        password: password,
        path: path,
        filesFirst: filesFirst,
      );
      _sessions[_sessions.indexOf(existing)] = fresh;
      _selectedId = fresh.id;
      openedGeneration++;
      notifyListeners();
      return fresh;
    }
    var session =
        existing ??
        OpenSession(
          id: 's${++_counter}',
          host: host,
          kind: kind,
          password: password,
          path: path,
          filesFirst: filesFirst,
        );
    if (existing == null) {
      _sessions.add(session);
    } else if (path != null) {
      session = OpenSession(
        id: existing.id,
        host: existing.host,
        kind: existing.kind,
        password: existing.password,
        path: path,
        pathRequest: existing.pathRequest + 1,
      );
      _sessions[_sessions.indexOf(existing)] = session;
    }
    _selectedId = session.id;
    openedGeneration++;
    notifyListeners();
    return session;
  }

  void select(String id) {
    if (_selectedId == id || !_sessions.any((s) => s.id == id)) return;
    _selectedId = id;
    notifyListeners();
  }

  /// Closes every tab at once.
  void closeAll() {
    if (_sessions.isEmpty) return;
    _sessions.clear();
    _selectedId = null;
    notifyListeners();
  }

  /// Closes a tab; the neighbour to its left (or right, at the edge) takes
  /// its place, as in a browser.
  void close(String id) {
    final i = _sessions.indexWhere((s) => s.id == id);
    if (i < 0) return;
    _sessions.removeAt(i);
    if (_selectedId == id) {
      _selectedId = _sessions.isEmpty
          ? null
          : _sessions[(i - 1).clamp(0, _sessions.length - 1)].id;
    }
    notifyListeners();
  }
}

/// Whether [a] and [b] reach the same place the same way: what a session
/// was opened with. A new label or tag doesn't matter; a new address does.
bool sameConnection(Host a, Host b) =>
    a.address == b.address &&
    a.port == b.port &&
    a.protocol == b.protocol &&
    a.username == b.username &&
    a.authMode == b.authMode &&
    a.sshKeyId == b.sshKeyId &&
    a.jumpHostId == b.jumpHostId &&
    a.gateway == b.gateway &&
    a.gatewayUsername == b.gatewayUsername;

/// Tells a session screen how it is being shown.
class SessionFrame extends InheritedWidget {
  const SessionFrame({
    required this.onClose,
    required this.selected,
    required super.child,
    super.key,
  });

  final VoidCallback onClose;

  /// Whether this tab is the one on screen.
  final bool selected;

  static SessionFrame? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SessionFrame>();

  @override
  bool updateShouldNotify(SessionFrame oldWidget) =>
      selected != oldWidget.selected || onClose != oldWidget.onClose;
}

/// Ends the session [context] belongs to: closes its tab, or pops its route
/// when it was opened on its own.
void closeSession(BuildContext context) {
  final frame = SessionFrame.maybeOf(context);
  if (frame != null) {
    frame.onClose();
  } else {
    Navigator.of(context).maybePop();
  }
}

/// Whether [context]'s session is the one on screen. True outside tabs.
bool isSessionVisible(BuildContext context) =>
    SessionFrame.maybeOf(context)?.selected ?? true;

/// Closes a session's tab, first asking when the user wants to be asked.
Future<void> requestCloseSession(
  BuildContext context,
  OpenSession session,
) async {
  final scope = AppScope.of(context);
  if (scope.settings.confirmDisconnect) {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l10n.sessionsDisconnectTitle(session.host.label)),
        content: Text(context.l10n.sessionsDisconnectBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.sessionsStay),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.l10n.commonDisconnect),
          ),
        ],
      ),
    );
    if (go != true) return;
  }
  scope.sessions.close(session.id);
}
