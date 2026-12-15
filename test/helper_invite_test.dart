// Opening an Invite a Helper link in the app, against a fake server that
// answers as the real one (helper_invite.rs): pasted in, checked without
// being used, kept beside the list (deviceFor finds it, fingerprint and
// all), and the offer carrying ?invite=; every state the web console's
// HelperInvite dialog has; and one opened signed out kept through sign-in.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/helper_invite_dialog.dart';
import 'package:periscope/features/server/helper_invite_link.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/server/server_settings.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

const Map<String, Object?> _help = <String, Object?>{
  'id': 7,
  'name': 'Kim-Laptop',
  'owner': 'Sam',
  'owner_id': 1,
  'group': '',
  'tags': <String>[],
  'access': 'ask',
  'about': <String, Object?>{'id': 'ubuntu', 'name': 'Ubuntu'},
  'fingerprint': 'ab:cd:ef:01:23:45:67:89:ab:cd:ef:01:23:45:67:89',
  'mine': false,
  'manage': false,
  'temporary': true,
  'online': true,
  'people': <Object>[],
  'last_seen': 0,
  'lan': <String>[],
  'macs': <String>[],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  // What the fake server answers the check with, by invite code.
  final answers = <String, http.Response>{};
  final asked = <Uri>[];
  final json = <String, String>{'content-type': 'application/json'};

  final client = MockClient((r) async {
    asked.add(r.url);
    switch (r.url.path) {
      case '/api/setup':
        return http.Response('{"needed":false,"name":"Home Lab"}', 200, headers: json);
      case '/api/me':
        return http.Response('{"id":2,"name":"Kim","username":"kim","role":"member"}', 200, headers: json);
      case '/api/devices':
        return http.Response('{"devices":[]}', 200, headers: json);
      case '/api/login':
        return http.Response('{"token":"t0k3n"}', 200, headers: json);
      case '/api/auth/providers':
        return http.Response('{"providers":[],"password_login":true}', 200, headers: json);
      case '/api/devices/7/connect':
        return http.Response('answer-sdp', 200);
    }
    if (r.url.path == '/api/devices/7/invited') {
      return answers[r.url.queryParameters['invite']] ??
          http.Response('{"error":"That invite has been used or has run out. Ask for a new one."}', 410, headers: json);
    }
    return http.Response('Not found', 404);
  });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{'server.token': 't0k3n'});
    dir = Directory.systemTemp.createTempSync('periscope-helper-invite');
    answers
      ..clear()
      ..['good'] = http.Response(jsonEncode(_help), 200, headers: json)
      ..['down'] = http.Response('{"error":"Couldn\'t reach the database."}', 500, headers: json);
    asked.clear();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<(PeriscopeServer, SessionManager)> open(
    WidgetTester t, {
    HelperInviteLink? link,
    bool signedOut = false,
  }) async {
    if (signedOut) FlutterSecureStorage.setMockInitialValues(<String, String>{});
    final server = await t.runAsync(() async {
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      final s = PeriscopeServer(settings: settings, vault: Vault(), client: client);
      await s.load();
      if (!signedOut) await s.signInWithToken('http://192.0.2.5:8090', 't0k3n');
      return s;
    });
    final sessions = SessionManager();
    await t.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: server!.settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: sessions,
        previews: PreviewStore(directoryOverride: dir),
        server: server,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => signedOut
                    ? showServerSignIn(context, server)
                    : showHelperInvite(context, server, link: link),
                child: const Text('Go'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Go'));
    await t.pumpAndSettle();
    return (server, sessions);
  }

  Future<void> paste(WidgetTester t, String text) async {
    await t.enterText(find.byKey(const ValueKey<String>('helper-invite-link')), text);
    await t.pump();
    await t.tap(find.text(tr.helperInviteOpen));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
  }

  testWidgets('a pasted invite opens its session, the offer carrying it', (t) async {
    final (server, sessions) = await open(t);
    expect(find.text(tr.helperInviteTitle), findsOneWidget);
    // Cancel first, the primary last; Open waits for a link.
    expect(
      t.getCenter(find.text(tr.commonCancel)).dx,
      lessThan(t.getCenter(find.text(tr.helperInviteOpen)).dx),
    );
    expect(
      t.widget<FilledButton>(find.ancestor(of: find.text(tr.helperInviteOpen), matching: find.byType(FilledButton))).onPressed,
      isNull,
    );

    await paste(t, 'not a link');
    expect(find.text(tr.helperInviteLinkBad), findsOneWidget);

    await paste(t, 'Join me: http://192.0.2.5:8090/connect/7?invite=good thanks');
    // Checked (not used: that's the offer's), and the session opened.
    expect(find.text(tr.helperInviteTitle), findsNothing);
    expect(asked.where((u) => u.path == '/api/devices/7/invited').single.queryParameters, <String, String>{'invite': 'good'});
    expect(sessions.sessions.single.host.id, 'server:7');
    expect(sessions.sessions.single.kind, SessionKind.desktop);
    // Beside the list: the session finds it, and pins its certificate.
    final d = server.deviceFor(sessions.sessions.single.host)!;
    expect(d.fingerprint, _help['fingerprint']);
    expect(server.devices, isEmpty);
    // The offer carries the invite.
    await t.runAsync(() => server.connect(7, 'offer-sdp', 'Pixel'));
    expect(asked.last.path, '/api/devices/7/connect');
    expect(asked.last.queryParameters, <String, String>{'invite': 'good'});
    // Signed out: forgotten.
    await t.runAsync(server.signOut);
    expect(server.deviceFor(sessions.sessions.single.host), isNull);
  });

  testWidgets("used or run out: This Invite Doesn't Work, with Close", (t) async {
    final (_, sessions) = await open(t);
    await paste(t, 'http://192.0.2.5:8090/connect/7?invite=used');
    expect(find.text(tr.helperInviteBadTitle), findsOneWidget);
    expect(find.text(tr.helperInviteGone), findsOneWidget);
    expect(find.text(tr.helpClose), findsOneWidget);
    expect(find.text(tr.commonTryAgain), findsNothing);
    expect(sessions.sessions, isEmpty);
  });

  testWidgets('the server failing: its words, with Try Again', (t) async {
    final (_, sessions) = await open(t);
    await paste(t, 'http://192.0.2.5:8090/connect/7?invite=down');
    expect(find.text("Couldn't reach the database."), findsOneWidget);
    // Fixed: Try Again opens it.
    answers['down'] = http.Response(jsonEncode(_help), 200, headers: json);
    await t.tap(find.text(tr.commonTryAgain));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(sessions.sessions.single.host.id, 'server:7');
  });

  testWidgets('a server too old to be asked: update it', (t) async {
    await open(t);
    await paste(t, 'http://192.0.2.5:8090/connect/8?invite=good');
    expect(find.text(tr.serverTooOld), findsOneWidget);
    expect(find.text(tr.commonTryAgain), findsOneWidget);
  });

  testWidgets("another server's: said, nothing asked", (t) async {
    await open(t);
    await paste(t, 'https://remote.example.com/connect/7?invite=good');
    expect(find.text(tr.helperInviteOtherServer('remote.example.com', '192.0.2.5:8090')), findsOneWidget);
    expect(asked.where((u) => u.path.endsWith('/invited')), isEmpty);
  });

  testWidgets('a bad link is said under the field, typing puts it away, Enter on nothing does nothing', (t) async {
    await open(t);
    final field = find.byKey(const ValueKey<String>('helper-invite-link'));
    await t.tap(field);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text(tr.helperInviteLinkBad), findsNothing);
    await paste(t, 'not a link');
    expect(find.text(tr.helperInviteLinkBad), findsOneWidget);
    await t.enterText(field, 'not a link!');
    await t.pump();
    expect(find.text(tr.helperInviteLinkBad), findsNothing);
    expect(asked.where((u) => u.path.endsWith('/invited')), isEmpty);
  });

  testWidgets('opened after signing in: straight to checking, then the session', (t) async {
    final link = HelperInviteLink.parse('http://192.0.2.5:8090/?next=%2Fconnect%2F7%3Finvite%3Dgood')!;
    final (_, sessions) = await open(t, link: link);
    expect(sessions.sessions.single.host.id, 'server:7');
  });

  testWidgets('opened signed out: sign in to its server, then on to it', (t) async {
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (server, sessions) = await open(t, signedOut: true);
    expect(server.signedIn, isFalse);
    await t.tap(find.text(tr.serverHaveLink));
    await t.pumpAndSettle();
    await t.enterText(
      find.descendant(of: find.byType(AlertDialog).last, matching: find.byType(TextField)),
      'http://192.0.2.5:8090/?next=%2Fconnect%2F7%3Finvite%3Dgood',
    );
    await t.pump();
    await t.tap(find.text(tr.commonContinue));
    await t.pumpAndSettle();
    // Back at signing in, to the invite's server, saying why.
    expect(find.text(tr.helperInviteSignInFirst('192.0.2.5:8090')), findsOneWidget);
    expect(find.text('http://192.0.2.5:8090'), findsOneWidget);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 800)));
    await t.pumpAndSettle();
    final fields = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
    await t.enterText(fields.at(1), 'kim');
    await t.enterText(fields.at(2), 'correct horse battery');
    await t.pump();
    await t.tap(find.ancestor(of: find.text(tr.serverSignIn), matching: find.byType(FilledButton)));
    for (var i = 0; i < 40 && sessions.sessions.isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 300));
    }
    // Signed in, and on to the invite: its session open.
    expect(server.signedIn, isTrue);
    expect(sessions.sessions.single.host.id, 'server:7');
    expect(server.pendingInvite, isNull);
  });

  test('kept through sign-in, for that server only, once', () async {
    final settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    final server = PeriscopeServer(settings: settings, vault: Vault(), client: client);
    await server.load();
    server.pendingInvite = HelperInviteLink.parse('http://192.0.2.5:8090/connect/7?invite=good');
    await server.signInWithToken('http://192.0.2.5:8090', 't0k3n');
    expect(server.takePendingInvite()?.code, 'good');
    expect(server.takePendingInvite(), isNull);
    server.pendingInvite = HelperInviteLink.parse('https://remote.example.com/connect/7?invite=good');
    expect(server.takePendingInvite(), isNull);
  });
}
