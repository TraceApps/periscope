import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'manage_common.dart';

/// Who is connected to which computer right now (everyone for an admin,
/// those on your own computers for anyone else), with a button to end one.
class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen>
    with ServerLoader<SessionsScreen, List<Map<String, Object?>>> {
  Timer? _every;

  PeriscopeServer get _server => AppScope.of(context).server!;

  @override
  Future<List<Map<String, Object?>>> fetch() async {
    final body = await _server.api('GET', '/sessions') as Map;
    return <Map<String, Object?>>[
      for (final s in body['sessions'] as List)
        (s as Map).cast<String, Object?>(),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Who is connected changes; the list follows while it's in front.
    _every ??= Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(reload()),
    );
  }

  @override
  void dispose() {
    _every?.cancel();
    super.dispose();
  }

  String _length(int since) {
    final s = DateTime.now().millisecondsSinceEpoch ~/ 1000 - since;
    if (s < 60) return '$s s';
    if (s < 3600) return '${s ~/ 60} min';
    final m = s % 3600 ~/ 60;
    return m == 0 ? '${s ~/ 3600} h' : '${s ~/ 3600} h $m min';
  }

  Future<void> _end(Map<String, Object?> s) async {
    final l = context.l10n;
    if (!await confirmAction(
      context,
      title: l.sessionsEndTitle,
      body: l.sessionsEndBody('${s['viewer']}', '${s['device']}'),
      action: l.sessionsEnd,
    )) {
      return;
    }
    if (!mounted) return;
    if (await attempt(
      context,
      () => _server.api('POST', '/devices/${s['device_id']}/disconnect'),
      done: l.sessionsEnded,
    )) {
      // The computer says it's free a moment later; the list follows.
      await reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final list = data;
    return Scaffold(
      appBar: AppBar(title: Text(l.manageSessions)),
      body: list == null
          ? LoadState(error: loadError, onRetry: () => unawaited(reload()))
          : AdaptivePage(
              children: <Widget>[
                SettingsGroup(
                  children: <Widget>[
                    if (list.isEmpty)
                      SettingsRow(
                        icon: PsIcons.stack,
                        title: l.sessionsNone,
                      ),
                    for (final s in list)
                      SettingsRow(
                        icon: PsIcons.monitor,
                        title: '${s['viewer']}',
                        subtitle:
                            '${l.sessionsOn('${s['device']}')} · ${_length((s['since'] as num).toInt())}',
                        trailing: TextButton(
                          onPressed: () => unawaited(_end(s)),
                          child: Text(l.sessionsEnd),
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}
