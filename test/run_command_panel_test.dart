// Run Command's panel against a server answering as the real one does:
// Ctrl+Enter (Cmd+Enter) runs it as the web console's field does, and a run
// that isn't there any more (404) stops the asking.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/server/manage/run_command_sheet.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  late Directory dir;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    dir = Directory.systemTemp.createTempSync('periscope-run');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// Every request the server was sent, and how it answers [path] (null:
  /// the run, done).
  Future<(List<http.Request>, PeriscopeServer)> server(
    WidgetTester t, {
    http.Response? Function(http.Request r)? answer,
  }) async {
    final asked = <http.Request>[];
    final s = await t.runAsync(() async {
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      final s = PeriscopeServer(
        settings: settings,
        vault: Vault(),
        client: MockClient((r) async {
          asked.add(r);
          if (answer?.call(r) case final a?) return a;
          return switch (r.url.path) {
            '/api/me' => http.Response('{"username":"jay","name":"Jay","role":"admin"}', 200),
            '/api/devices' => http.Response('{"devices":[]}', 200),
            '/api/commands' => http.Response('{"id":5}', 200),
            '/api/commands/5' => http.Response(
              jsonEncode(<String, Object?>{
                'id': 5,
                'command': 'uname -a',
                'run_as': 'agent',
                'timeout': 60,
                'results': <Object?>[
                  <String, Object?>{'device': 7, 'name': 'Desk', 'state': 'done', 'exit': 0, 'output': 'Linux', 'cut': false},
                ],
              }),
              200,
            ),
            _ => http.Response('{}', 200),
          };
        }),
      );
      await s.load();
      await s.signInWithToken('http://srv', 't0k3n');
      return s;
    });
    return (asked, s!);
  }

  Future<void> open(WidgetTester t, PeriscopeServer s, {List<(int, String)> devices = const <(int, String)>[], int? run}) async {
    final hosts = HostStore(directoryOverride: dir);
    await t.runAsync(hosts.load);
    await t.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: s.settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: s,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: RunCommandPanel(server: s, devices: devices, run: run)),
        ),
      ),
    );
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  }

  Future<void> chord(WidgetTester t, LogicalKeyboardKey modifier) async {
    await t.sendKeyDownEvent(modifier);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(modifier);
    await settle(t);
  }

  testWidgets('Ctrl+Enter in the command runs it, as the web console', (t) async {
    final (asked, s) = await server(t);
    await open(t, s, devices: const <(int, String)>[(7, 'Desk')]);
    await t.enterText(find.byKey(const ValueKey('run-command-field')), 'uname -a');
    await chord(t, LogicalKeyboardKey.controlLeft);
    final posts = asked.where((r) => r.method == 'POST' && r.url.path == '/api/commands').toList();
    expect(posts, hasLength(1));
    expect(jsonDecode(posts.single.body)['command'], 'uname -a');
    expect(find.text(l.runCommandResultsTitle), findsOneWidget);
    await close(t);
  });

  testWidgets('Cmd+Enter asks first for more than one computer; empty does nothing', (t) async {
    final (asked, s) = await server(t);
    await open(t, s, devices: const <(int, String)>[(7, 'Desk'), (9, 'Laptop')]);
    await chord(t, LogicalKeyboardKey.metaLeft);
    expect(find.text(l.runCommandTitleMany(2)), findsOneWidget, reason: 'nothing typed: still composing');
    await t.enterText(find.byKey(const ValueKey('run-command-field')), 'uptime');
    await chord(t, LogicalKeyboardKey.metaLeft);
    expect(find.text(l.runCommandConfirmTitle(2)), findsOneWidget);
    expect(asked.where((r) => r.url.path == '/api/commands'), isEmpty);
    await close(t);
  });

  testWidgets("a run that isn't there any more stops the asking, with Try Again", (t) async {
    final (asked, s) = await server(
      t,
      answer: (r) => r.url.path == '/api/commands/5'
          ? http.Response('{"error":"That run isn\'t there any more."}', 404)
          : null,
    );
    await open(t, s, run: 5);
    int gets() => asked.where((r) => r.url.path == '/api/commands/5').length;
    expect(gets(), 1);
    expect(find.text(l.manageTryAgain), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(seconds: 1));
      await settle(t);
    }
    expect(gets(), 1, reason: 'no more asking once it is gone');
    // Run Again is there, off until there's a result (the web's the same).
    final again = t.widget<FilledButton>(find.ancestor(of: find.text(l.runAgain), matching: find.byWidgetPredicate((w) => w is FilledButton)));
    expect(again.onPressed, isNull);
    await close(t);
  });
}

/// Lets the requests be answered, then draws what they brought.
Future<void> settle(WidgetTester t) async {
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await t.pump();
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await t.pump();
}
