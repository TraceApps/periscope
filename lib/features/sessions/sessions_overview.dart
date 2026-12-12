import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import '../server/manage/manage_common.dart';
import '../server/periscope_server.dart';
import 'session_manager.dart';

/// Sessions, as the web console's page has them: Yours (what's open on this
/// device, to switch to or end), then, signed in to a server, Everyone for
/// an admin or who is on your own computers for anyone else, with End
/// Session.
class SessionsOverview extends StatefulWidget {
  const SessionsOverview({
    required this.active,
    required this.onShowHosts,
    this.title = true,
    super.key,
  });

  /// On screen: only then does it ask the server, or count up.
  final bool active;

  /// Goes to Computers, from Yours when nothing is open.
  final VoidCallback onShowHosts;

  /// Its own header: not under the session tabs, which name it.
  final bool title;

  @override
  State<SessionsOverview> createState() => _SessionsOverviewState();
}

class _SessionsOverviewState extends State<SessionsOverview> {
  List<Map<String, Object?>>? _server;
  String? _error;
  Timer? _every;
  int _ticks = 0;

  PeriscopeServer? get _signedIn {
    final server = AppScope.of(context).server;
    return (server?.signedIn ?? false) ? server : null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(SessionsOverview old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _follow();
  }

  @override
  void dispose() {
    _every?.cancel();
    super.dispose();
  }

  /// While on screen: the server's list every 5 s, and the times each
  /// second; nothing behind another place.
  void _follow() {
    if (!widget.active) {
      _every?.cancel();
      _every = null;
      return;
    }
    if (_every != null) return;
    unawaited(_load());
    _every = Timer.periodic(const Duration(seconds: 1), (_) {
      if (++_ticks % 5 == 0) unawaited(_load());
      if (mounted) setState(() {});
    });
  }

  Future<void> _load() async {
    final server = _signedIn;
    if (server == null) return;
    try {
      final body = await server.api('GET', '/sessions') as Map;
      if (!mounted) return;
      setState(() {
        _server = <Map<String, Object?>>[
          for (final s in body['sessions'] as List)
            (s as Map).cast<String, Object?>(),
        ];
        _error = null;
      });
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _end(Map<String, Object?> s) async {
    final l = context.l10n;
    final server = _signedIn;
    if (server == null) return;
    if (!await confirmAction(
      context,
      title: l.sessionsEndTitle,
      // And how to stop them for good, as the web's says it.
      body:
          '${l.sessionsEndBody('${s['viewer']}', '${s['device']}')} '
          '${l.sessionsEndForGood}',
      action: l.sessionsEnd,
    )) {
      return;
    }
    if (!mounted) return;
    if (await attempt(
      context,
      // One person's alone where the computer can (Together).
      () => server.api(
        'POST',
        s['alone'] == false
            ? '/devices/${s['device_id']}/disconnect'
                  '?who=${Uri.encodeQueryComponent('${s['viewer']}')}'
            : '/devices/${s['device_id']}/disconnect',
      ),
      done: l.sessionsEnded,
    )) {
      // The computer says it's free a moment later; the list follows.
      await _load();
    }
  }

  /// How long it's been open, in the same words as Activity's durations
  /// (and the web console's Sessions).
  static String _length(AppLocalizations l, Duration d) {
    final s = d.inSeconds;
    if (s < 60) return l.evSeconds(s);
    if (s < 3600) return l.evMinutes(s ~/ 60);
    final m = s % 3600 ~/ 60;
    return m == 0 ? l.evHours(s ~/ 3600) : l.evHoursMinutes(s ~/ 3600, m);
  }

  static IconData _icon(SessionKind kind) => switch (kind) {
    SessionKind.desktop => PsIcons.screencast,
    SessionKind.terminal => PsIcons.terminal,
    SessionKind.files => PsIcons.folderOpen,
  };

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final scope = AppScope.of(context);
    final manager = scope.sessions;
    final server = _signedIn;
    final admin = server?.role == 'admin';
    final now = DateTime.now();
    final mine = manager.sessions;
    // Computers on the server open here are under Yours, not twice.
    final here = <int>{
      for (final s in mine)
        if (server?.deviceFor(s.host) case final d?) d.id,
    };
    // This person's own on a computer open here is under Yours; others on
    // it (Together) stay listed.
    final others = (_server ?? const <Map<String, Object?>>[])
        .where(
          (s) =>
              !((s['you'] as bool? ?? true) &&
                  here.contains((s['device_id'] as num?)?.toInt())),
        )
        .toList();
    // How many are on each computer: whoever's in control is said where
    // there's more than one.
    final onEach = <int?, int>{};
    for (final s in _server ?? const <Map<String, Object?>>[]) {
      final id = (s['device_id'] as num?)?.toInt();
      onEach[id] = (onEach[id] ?? 0) + 1;
    }

    String kind(SessionKind k) => switch (k) {
      SessionKind.desktop => l.settingsRemoteDesktop,
      SessionKind.terminal => l.settingsTerminal,
      SessionKind.files => l.navFiles,
    };

    final page = AdaptivePage(
      header: widget.title
          ? PageHeader(
              title: l.navSessions,
              intro: server == null
                  ? null
                  : admin
                  ? l.sessionsIntroAdmin
                  : l.sessionsIntroMember,
            )
          : null,
      children: <Widget>[
        SettingsGroup(
          title: l.sessionsYours,
          empty: EmptyCard(
            compact: true,
            icon: PsIcons.stack,
            title: l.sessionsNothingOpen,
            body: l.sessionsNothingOpenBody,
            actions: <Widget>[
              FilledButton(
                onPressed: widget.onShowHosts,
                child: Text(l.sessionsGoToHosts),
              ),
            ],
          ),
          children: <Widget>[
            for (final s in mine)
              SettingsRow(
                icon: _icon(s.kind),
                title: s.host.label,
                subtitle: <String>[
                  kind(s.kind),
                  if (manager.openedAt(s.id) case final at?)
                    _length(l, now.difference(at)),
                ].join(', '),
                onTap: () => manager.select(s.id),
                // Labeled, as the web's.
                trailing: OutlinedButton(
                  onPressed: () => unawaited(requestCloseSession(context, s)),
                  child: Text(l.commonDisconnect),
                ),
              ),
          ],
        ),
        if (server != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // A refresh that failed: said over the list it last had,
              // with Try Again (the list stays).
              if (_error != null && _server != null)
                LoadErrorBanner(
                  error: _error!,
                  onRetry: () => unawaited(_load()),
                ),
              SettingsGroup(
                title: admin ? l.sessionsEveryone : l.sessionsOnYourComputers,
                empty: _server == null
                    ? (_error != null
                          ? LoadErrorBanner(
                              error: _error!,
                              onRetry: () => unawaited(_load()),
                            )
                          : const PageLoading())
                    : EmptyCard(
                        compact: true,
                        icon: PsIcons.stack,
                        title: l.sessionsNobodyElse,
                      ),
                children: <Widget>[
                  for (final s in others)
                    SettingsRow(
                      icon: PsIcons.screencast,
                      // Their computer's OS, as everywhere else.
                      leading: serverOsBadge(
                        s['os'] as String?,
                        size: 30,
                      ),
                      title: '${s['viewer']}',
                      subtitle: <String>[
                        l.sessionsOn('${s['device']}'),
                        if (s['control'] == true &&
                            (onEach[(s['device_id'] as num?)?.toInt()] ?? 0) >
                                1)
                          l.sessionsInControl,
                        if (admin) '${s['owner']}',
                        _length(
                          l,
                          now.difference(
                            DateTime.fromMillisecondsSinceEpoch(
                              ((s['since'] as num?) ?? 0).toInt() * 1000,
                            ),
                          ),
                        ),
                      ].join(', '),
                      trailing: OutlinedButton(
                        onPressed: () => unawaited(_end(s)),
                        child: Text(l.sessionsEnd),
                      ),
                    ),
                ],
              ),
            ],
          ),
      ],
    );
    if (!widget.title) return Material(color: c.canvas, child: page);
    return Scaffold(body: page);
  }
}
