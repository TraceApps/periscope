import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import 'manage/sessions_screen.dart';
import 'periscope_server.dart';

/// Who is connected to the server's computers right now, for the Sessions
/// tab's empty state: your own sessions are the tab, and this is everyone
/// else's. Nothing when signed out, when nobody is connected or when the list
/// can't be had, so it only ever adds something worth reading.
class ConnectedNow extends StatefulWidget {
  const ConnectedNow({super.key});

  @override
  State<ConnectedNow> createState() => _ConnectedNowState();
}

class _ConnectedNowState extends State<ConnectedNow> {
  List<Map<String, Object?>> _sessions = const <Map<String, Object?>>[];
  Timer? _every;

  PeriscopeServer? get _server => AppScope.of(context).server;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_every != null) return;
    unawaited(_load());
    _every = Timer.periodic(
      const Duration(seconds: 8),
      (_) => unawaited(_load()),
    );
  }

  @override
  void dispose() {
    _every?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final server = _server;
    if (server == null || !server.signedIn || server.needsSignIn) {
      if (_sessions.isNotEmpty && mounted) {
        setState(() => _sessions = const <Map<String, Object?>>[]);
      }
      return;
    }
    try {
      final body = await server.api('GET', '/sessions') as Map;
      final list = <Map<String, Object?>>[
        for (final s in body['sessions'] as List)
          (s as Map).cast<String, Object?>(),
      ];
      if (mounted) setState(() => _sessions = list);
    } on Object {
      // Optional: nothing shows if it can't be had.
    }
  }

  String _length(int since) {
    final s = DateTime.now().millisecondsSinceEpoch ~/ 1000 - since;
    if (s < 60) return '$s s';
    if (s < 3600) return '${s ~/ 60} min';
    final m = s % 3600 ~/ 60;
    return m == 0 ? '${s ~/ 3600} h' : '${s ~/ 3600} h $m min';
  }

  @override
  Widget build(BuildContext context) {
    final server = _server;
    if (server == null || _sessions.isEmpty) return const SizedBox.shrink();
    final l = context.l10n;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: const EdgeInsets.only(top: Tk.s5),
        child: SettingsGroup(
          title: l.connectedNowTitle(server.title),
          children: <Widget>[
            for (final s in _sessions.take(4))
              SettingsRow(
                icon: PsIcons.monitor,
                title: '${s['viewer']}',
                subtitle:
                    '${l.sessionsOn('${s['device']}')} · ${_length((s['since'] as num).toInt())}',
              ),
            SettingsLink(
              icon: PsIcons.stack,
              title: l.connectedNowAll,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SessionsScreen()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
