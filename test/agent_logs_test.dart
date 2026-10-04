import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/manage/agent_logs.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';

int _at(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// intl puts a narrow no-break space before AM and PM.
String plain(String s) => s.replaceAll('\u202f', ' ');

void main() {
  final l = AppLocalizationsEn();
  final now = DateTime(2026, 10, 4, 9, 30);

  test('logs are named and described as on the web', () {
    const session = AgentLog(id: 'a', kind: 'session', viewers: ['Sam', 'Ana']);
    expect(agentLogTitle(l, session), 'Session with Sam, Ana');
    expect(
      agentLogTitle(l, const AgentLog(id: 'b', kind: 'session')),
      'Session',
    );
    expect(
      agentLogTitle(l, const AgentLog(id: 'c', kind: 'agent')),
      'Between Sessions',
    );
    expect(
      agentLogTitle(l, const AgentLog(id: 'd', kind: 'output')),
      'Other Output',
    );
    expect(
      agentLogTitle(l, const AgentLog(id: 'newest', kind: 'older')),
      'Agent Log',
    );

    expect(agentLogLength(l, 30), 'Under 1 min');
    expect(agentLogLength(l, 12 * 60 + 5), '12 min');
    expect(agentLogLength(l, 7200), '2 h');
    expect(agentLogLength(l, 7500), '2 h 5 min');

    final ended = AgentLog(
      id: 'e',
      kind: 'session',
      started: _at(DateTime(2026, 10, 4, 7, 26)),
      ended: _at(DateTime(2026, 10, 4, 7, 38)),
      bytes: 48 * 1024,
      detailed: true,
    );
    expect(
      plain(agentLogDetail(l, ended, now, 'en_US')),
      'Today 7:26 AM · 12 min · 48 KB · Detailed',
    );
    final live = AgentLog(
      id: 'f',
      kind: 'session',
      started: _at(DateTime(2026, 10, 4, 9, 27)),
      bytes: 100,
    );
    expect(live.live, isTrue);
    expect(
      plain(agentLogDetail(l, live, now, 'en_US')),
      'Today 9:27 AM · 3 min so far · 1 KB',
    );
    final yesterday = AgentLog(
      id: 'g',
      kind: 'output',
      started: _at(DateTime(2026, 10, 3, 21, 10)),
      bytes: 2048,
    );
    expect(
      plain(agentLogDetail(l, yesterday, now, 'en_US')),
      'Yesterday 9:10 PM · 2 KB',
    );
    final older = AgentLog(
      id: 'h',
      kind: 'agent',
      started: _at(DateTime(2026, 10, 2, 21, 10)),
      ended: _at(DateTime(2026, 10, 2, 21, 40)),
    );
    expect(
      plain(agentLogDetail(l, older, now, 'en_US')),
      'Oct 2, 9:10 PM · 30 min',
    );

    final parsed = AgentLog.fromJson(<String, dynamic>{
      'id': '2026-10-04-072604-session',
      'kind': 'session',
      'started': 1,
      'ended': null,
      'viewers': ['Sam'],
      'bytes': 5,
    });
    expect((parsed.id, parsed.live), ('2026-10-04-072604-session', true));
    expect(parsed.viewers, ['Sam']);
  });

  late Directory dir;
  setUp(
    () => dir = Directory.systemTemp.createTempSync('periscope-agent-logs'),
  );
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('lists the logs and reads the one picked', (tester) async {
    final read = <String>[];
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: SettingsStore(directoryOverride: dir),
        vault: Vault(),
        probe: ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: AgentLogsScreen(
            id: 3,
            name: 'WIN-DESKTOP',
            now: () => now,
            fetchList: () async => <AgentLog>[
              AgentLog(
                id: 's1',
                kind: 'session',
                viewers: const ['Sam'],
                started: _at(DateTime(2026, 10, 4, 9, 20)),
                bytes: 4096,
              ),
              AgentLog(
                id: 'r1',
                kind: 'agent',
                started: _at(DateTime(2026, 10, 4, 6)),
                bytes: 1024,
              ),
            ],
            fetchLog: (id) async {
              read.add(id);
              return '09:20:01.000 Sam connecting through the server\n09:20:02.000 viewer joining\n';
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Agent Logs'), findsOneWidget);
    expect(find.text('Session with Sam'), findsOneWidget);
    expect(find.text('Now'), findsOneWidget);
    expect(find.text('Between Sessions'), findsOneWidget);
    await tester.tap(find.text('Session with Sam'));
    await tester.pumpAndSettle();
    expect(read, ['s1']);
    expect(find.textContaining('viewer joining'), findsOneWidget);
    expect(find.textContaining('Newest at the bottom'), findsOneWidget);
  });
}
