import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/server/account_place.dart';
import 'package:periscope/features/hosts/ui/host_editor.dart';
import 'package:periscope/features/server/help_someone.dart';
import 'package:periscope/features/server/server_settings.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';
import 'field_finder.dart';

/// A Periscope Server with one account and two computers, one on.
class _Server {
  final List<http.Request> requests = <http.Request>[];
  bool signedOut = false;
  bool helpedUp = false;
  bool helpOpened = false;
  bool helpCanceled = false;

  /// Set: a new Help Someone code is refused, with this.
  String? helpRefused;

  /// The account has two-step verification on: this code, as well.
  String? twoStep;

  /// A new server, with no admin yet.
  bool setupNeeded = false;

  /// The public address services the list of computers names; null for a
  /// server from before it named any.
  List<String>? stun;

  /// Restores from a backup sent at setup: code, passphrase, the file.
  final List<(String?, String?, String)> restores =
      <(String?, String?, String)>[];

  late final MockClient client = MockClient((r) async {
    requests.add(r);
    final json = <String, String>{'content-type': 'application/json'};
    switch ((r.method, r.url.path)) {
      case ('POST', '/api/login'):
        final body = jsonDecode(r.body) as Map;
        if (body['password'] != 'correct horse battery') {
          return http.Response(
            '{"error":"That username and password don\'t match."}',
            401,
            headers: json,
          );
        }
        // Not expect(): a code typed in sends this from inside enterText.
        if (body['app'] != true) return http.Response('{"error":"app"}', 400);
        // Spaces don't count, as on the real server (two_step.rs).
        final code = (body['code'] as String?)?.replaceAll(RegExp(r'\s'), '');
        if (twoStep != null && code != twoStep) {
          return http.Response(
            jsonEncode(<String, Object>{
              'error': code == null
                  ? 'Enter the code from your authenticator app.'
                  : "That code isn't right. Try the newest one.",
              'two_step': true,
            }),
            401,
            headers: json,
          );
        }
        return http.Response('{"ok":true,"token":"t0k3n"}', 200, headers: json);
      case ('GET', '/api/auth/providers'):
        return http.Response('{"providers":[]}', 200, headers: json);
      case ('GET', '/api/setup'):
        return http.Response(
          '{"needed":$setupNeeded,"name":"Home Lab"}',
          200,
          headers: json,
        );
      case ('GET', '/api/me'):
        return http.Response(
          '{"id":1,"name":"Jay","username":"jay","role":"admin"}',
          200,
          headers: json,
        );
      case ('GET', '/api/devices'):
        if (signedOut) return http.Response('{"error":"x"}', 401);
        expect(r.headers['Authorization'], 'Bearer t0k3n');
        return http.Response(
          jsonEncode(<String, Object?>{
            'stun': ?stun,
            'devices': <Object?>[
              <String, Object?>{
                'id': 1,
                'name': 'Desk',
                'owner': 'Jay',
                'group': 'Home',
                'access': 'unattended',
                'fingerprint': 'AB:CD',
                'online': true,
                'viewer': 'Jay (Chrome on Linux)',
                'last_seen': 0,
                'about': <String, Object?>{
                  'id': 'arch',
                  'name': 'Arch Linux',
                  'desktop': 'KDE Plasma 6.7.5',
                },
              },
              <String, Object?>{
                'id': 2,
                'name': 'Laptop',
                'owner': 'Jay',
                'group': 'Home',
                'access': 'ask',
                'fingerprint': 'EF:01',
                'online': false,
                'viewer': null,
                'last_seen': 0,
                'about': <String, Object?>{},
                // Periscope Help, handed over from Desk.
                'temporary': true,
                'handed_from': 1,
              },
            ],
          }),
          200,
          headers: json,
        );
      case ('POST', '/api/devices/1/connect'):
        expect(r.headers['X-Periscope-Viewer'], 'Pixel');
        return http.Response('v=0 answer', 200);
      case ('POST', '/api/devices/2/connect'):
        return http.Response('{"error":"Laptop is offline."}', 409);
      case ('POST', '/api/join-links') when helpRefused != null:
        return http.Response(
          jsonEncode(<String, String>{'error': helpRefused!}),
          409,
          headers: json,
        );
      case ('POST', '/api/join-links'):
        expect(jsonDecode(r.body), <String, Object>{'help': true});
        return http.Response(
          '{"token":"HELP1-TOKEN","url":"http://srv:8090/help/HELP1-TOKEN","command":"x","expires":0,"code":"487249705","code_page":"http://srv:8090/help","qr":"<svg xmlns=\'http://www.w3.org/2000/svg\' viewBox=\'0 0 4 4\'><rect width=\'2\' height=\'2\'/></svg>"}',
          200,
          headers: json,
        );
      case ('GET', '/api/join-links/HELP1-TOKEN'):
        return http.Response(
          helpedUp
              ? '{"joined":"Desk","device":1,"online":true}'
              : '{"joined":null,"device":null,"online":false,"opened":$helpOpened,"usable":${!helpCanceled}}',
          200,
          headers: json,
        );
      case ('DELETE', '/api/join-links/HELP1-TOKEN'):
        if (helpedUp) {
          return http.Response('{"error":"They\'ve joined already."}', 409, headers: json);
        }
        helpCanceled = true;
        return http.Response('{"canceled":true}', 200, headers: json);
      case ('POST', '/api/logout'):
        return http.Response('{"ok":true}', 200);
      // A new server started from a backup instead (backup.rs setup_restore).
      case ('PUT', '/api/setup/restore'):
        final code = r.headers['x-setup-code'];
        final sent = r.headers['x-backup-passphrase'];
        final passphrase = sent == null ? null : utf8.decode(base64Decode(sent));
        restores.add((code, passphrase, utf8.decode(r.bodyBytes)));
        // Never a pooled connection: a refusal before the file is read
        // closes it (a reused one broke the next try on a real server).
        if (r.persistentConnection) {
          return http.Response('{"error":"pooled"}', 400, headers: json);
        }
        // Any case, as the real server takes it.
        if (code?.trim().toUpperCase() != 'K7Q2M-X9PDA-3RT8C') {
          return http.Response(
            '{"error":"That setup code isn\'t right. It\'s in the server\'s log."}',
            403,
            headers: json,
          );
        }
        if (passphrase != 'right') {
          return http.Response(
            jsonEncode(<String, String>{
              'error': passphrase == null
                  ? 'This backup is locked with a passphrase.'
                  : "That passphrase doesn't open this backup.",
            }),
            428,
            headers: json,
          );
        }
        setupNeeded = false;
        return http.Response('{"ok":true}', 200, headers: json);
    }
    return http.Response('Not found', 404);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('periscope-server');
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<(PeriscopeServer, _Server, SettingsStore)> make() async {
    final settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    final fake = _Server();
    final server = PeriscopeServer(
      settings: settings,
      vault: Vault(),
      client: fake.client,
    );
    await server.load();
    return (server, fake, settings);
  }

  test('addresses without a scheme are https', () {
    expect(
      PeriscopeServer.normalize('remote.example.com/'),
      'https://remote.example.com',
    );
    expect(
      PeriscopeServer.normalize(' http://198.51.100.10:8090 '),
      'http://198.51.100.10:8090',
    );
  });

  test('signs in, lists the computers as hosts, connects', () async {
    final (server, fake, settings) = await make();
    await expectLater(
      server.signIn('http://srv:8090', 'jay', 'wrong'),
      throwsA(isA<ServerException>()),
    );
    expect(server.signedIn, isFalse);

    await server.signIn('http://srv:8090', 'jay', 'correct horse battery');
    expect(server.signedIn, isTrue);
    expect(settings.serverAccountName, 'Jay');
    expect(await Vault().secret('server.token'), 't0k3n');
    // Its name, once it's said.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(server.title, 'Home Lab');

    final hosts = server.hosts;
    expect(hosts.map((h) => h.label), <String>['Desk', 'Laptop']);
    final desk = hosts.first;
    expect(desk.fromServer, isTrue);
    expect(desk.protocol, Protocol.agent);
    expect((desk.address, desk.port), ('srv', 8090));
    expect(desk.os?.name, 'Arch Linux');
    expect(desk.notes, 'In use by Jay (Chrome on Linux)');
    expect(server.statusOf(desk), Reachability.reachable);
    expect(server.statusOf(hosts.last), Reachability.unreachable);
    expect(server.deviceFor(desk)?.fingerprint, 'AB:CD');
    expect(server.deviceFor(desk)?.handedFrom, isNull);
    expect(server.deviceFor(hosts.last)?.handedFrom, 1);

    expect(await server.connect(1, 'v=0 offer', 'Pixel'), 'v=0 answer');

    // Helping someone: a link, then their computer once it's up.
    final link = await server.makeHelpLink();
    expect(link.url, 'http://srv:8090/help/HELP1-TOKEN');
    // And the code to read out, at the page it's typed on.
    expect((link.code, link.codePage), ('487249705', 'http://srv:8090/help'));
    expect(link.qr, startsWith('<svg'));
    expect(await server.helped(link), isNull);
    expect((await server.helpProgress(link)).opened, isFalse);
    fake.helpOpened = true;
    expect((await server.helpProgress(link)).opened, isTrue);
    expect(link.expires, 0);
    // Not run out while it works; Cancel Code takes it back, and it's said
    // to have run out.
    expect((await server.helpProgress(link)).ranOut, isFalse);
    await server.cancelHelpLink(link);
    expect((await server.helpProgress(link)).ranOut, isTrue);
    fake.helpCanceled = false;
    fake.helpedUp = true;
    expect((await server.helped(link))?.id, 'server:1');
    // Too late to take back: said, not closed as if it were.
    await expectLater(
      server.cancelHelpLink(link),
      throwsA(isA<ServerException>().having((e) => e.message, 'message', "They've joined already.")),
    );
    await expectLater(
      server.connect(2, 'v=0 offer', 'Pixel'),
      throwsA(
        isA<ServerException>().having(
          (e) => e.message,
          'message',
          'Laptop is offline.',
        ),
      ),
    );

    // Signed out on the server: said so, and nothing listed.
    fake.signedOut = true;
    await server.refresh();
    expect(server.devices, isEmpty);
    expect(server.error, isNotNull);

    await server.signOut();
    expect(server.signedIn, isFalse);
    expect(settings.serverUrl, isNull);
    expect(await Vault().secret('server.token'), isNull);
  });

  test('a session asks the public address services the server names, and '
      'the built-in ones only for a server that names none', () async {
    final (server, fake, _) = await make();
    // Not signed in: nothing known, as with an older server.
    expect(server.stun, isNull);
    // An older server: its list of computers names none.
    await server.signIn('http://srv:8090', 'jay', 'correct horse battery');
    expect(server.devices, hasLength(2));
    expect(server.stun, isNull);
    // Its own services: exactly those.
    fake.stun = <String>['192.0.2.53:3478', 'stun.example.com:3478'];
    await server.refresh();
    expect(server.stun, <String>['192.0.2.53:3478', 'stun.example.com:3478']);
    // Off on the server (or every connection relayed): an empty list, which
    // is not the same as none named.
    fake.stun = <String>[];
    await server.refresh();
    expect(server.stun, isEmpty);
    expect(server.stun, isNotNull);
    // Signed out: forgotten, with the computers.
    await server.signOut();
    expect(server.stun, isNull);

    // As the list's body says it; anything that isn't a list of names is
    // none named.
    expect(PeriscopeServer.stunFrom(<String, Object?>{'devices': <Object?>[]}), isNull);
    expect(PeriscopeServer.stunFrom(<String, Object?>{'stun': 'off'}), isNull);
    expect(PeriscopeServer.stunFrom(<String, Object?>{'stun': null}), isNull);
    expect(PeriscopeServer.stunFrom(<String, Object?>{'stun': <Object?>[]}), isEmpty);
    expect(
      PeriscopeServer.stunFrom(<String, Object?>{
        'stun': <Object?>[' 192.0.2.53:3478 ', 7, '', 'stun.example.com:3478'],
      }),
      <String>['192.0.2.53:3478', 'stun.example.com:3478'],
    );
  });

  test('asks for the two-step code once the password is right', () async {
    final (server, fake, _) = await make();
    fake.twoStep = '123456';
    await expectLater(
      server.signIn('http://srv:8090', 'jay', 'correct horse battery'),
      throwsA(isA<ServerException>().having((e) => e.twoStep, 'twoStep', true)),
    );
    // A wrong password says nothing of it.
    await expectLater(
      server.signIn('http://srv:8090', 'jay', 'wrong'),
      throwsA(
        isA<ServerException>().having((e) => e.twoStep, 'twoStep', false),
      ),
    );
    await expectLater(
      server.signIn(
        'http://srv:8090',
        'jay',
        'correct horse battery',
        code: '000000',
      ),
      throwsA(
        isA<ServerException>().having(
          (e) => e.message,
          'message',
          "That code isn't right. Try the newest one.",
        ),
      ),
    );
    expect(server.signedIn, isFalse);
    await server.signIn(
      'http://srv:8090',
      'jay',
      'correct horse battery',
      code: ' 123456 ',
    );
    expect(server.signedIn, isTrue);
  });

  testWidgets('Account signs in and shows the account', (tester) async {
    final (server, _, settings) = await tester.runAsync(make) ?? (throw 'no');
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: server,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: const AccountPlace(),
        ),
      ),
    );
    expect(find.text('Not Signed In'), findsOneWidget);
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In to a Server'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'http://srv:8090');
    await tester.enterText(fields.at(1), 'jay');
    await tester.enterText(fields.at(2), 'correct horse battery');
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      // The sign-in's requests, answered by the fake.
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.text('Sign In to a Server'), findsNothing);
    expect(find.text('Jay'), findsOneWidget);
    expect(find.text('jay on Home Lab'), findsOneWidget);
    expect(find.text('Sign Out'), findsOneWidget);
  });

  testWidgets('Forgot Password? says who to ask on a server without email', (
    tester,
  ) async {
    final (server, _, settings) = await tester.runAsync(make) ?? (throw 'no');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showServerSignIn(context, server),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    // Not before the server has said whether it can mail a link.
    expect(find.text('Forgot Password?'), findsNothing);
    await tester.enterText(find.byType(TextField).at(0), 'http://srv:8090');
    // The address is asked what it offers a moment after typing stops.
    await tester.pump(const Duration(milliseconds: 700));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    // Under Sign In now, as the web's: scrolled to on a short test screen.
    await tester.ensureVisible(find.text('Forgot Password?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot Password?'));
    await tester.pumpAndSettle();
    expect(find.text('Reset Your Password'), findsOneWidget);
    expect(
      find.text(
        "This server can't send email, so ask an admin for a reset link: "
        'they make one from your page in People.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('periscope-server reset-password <username>'),
      findsOneWidget,
    );
    await tester.tap(find.text('Back to Sign In'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In to a Server'), findsOneWidget);
  });

  testWidgets('sign-in names the server once it answers, and Sign In waits '
      'for both fields', (tester) async {
    final (server, _, settings) = await tester.runAsync(make) ?? (throw 'no');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showServerSignIn(context, server),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    FilledButton signIn() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Sign In'),
    );
    expect(find.text('Home Lab'), findsNothing);
    await tester.enterText(find.byType(TextField).at(0), 'http://srv:8090');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Home Lab'), findsOneWidget);
    expect(signIn().onPressed, isNull);
    await tester.enterText(find.byType(TextField).at(1), 'jay');
    await tester.pump();
    expect(signIn().onPressed, isNull);
    await tester.enterText(find.byType(TextField).at(2), 'pw');
    await tester.pump();
    expect(signIn().onPressed, isNotNull);
  });

  testWidgets('signing in over http:// to the internet says it is not '
      'encrypted, and still signs in', (tester) async {
    final (server, _, settings) = await tester.runAsync(make) ?? (throw 'no');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showServerSignIn(context, server),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final note = find.textContaining('Not encrypted:');
    final address = find.byType(TextField).at(0);
    await tester.enterText(address, 'http://203.0.113.5:28740');
    await tester.pump();
    expect(note, findsOneWidget);
    await tester.enterText(address, 'http://192.168.1.5:28740');
    await tester.pump();
    expect(note, findsNothing);
    await tester.enterText(address, '203.0.113.5:28740');
    await tester.pump();
    expect(note, findsNothing, reason: 'no scheme is https://');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Help Someone shows the code and the link as a QR code', (
    tester,
  ) async {
    final (server, _, settings) = await tester.runAsync(make) ?? (throw 'no');
    await tester.runAsync(
      () => server.signIn('http://srv:8090', 'jay', 'correct horse battery'),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showHelpSomeone(context, server),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Get a Code'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.text('487 249 705'), findsOneWidget);
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.textContaining("point their phone's camera"), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
  });

  testWidgets('Help Someone: a code that ran out, and a new one refused, '
      'says why', (tester) async {
    final (server, fake, _) = await tester.runAsync(make) ?? (throw 'no');
    await tester.runAsync(
      () => server.signIn('http://srv:8090', 'jay', 'correct horse battery'),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showHelpSomeone(context, server),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Get a Code'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.text('487 249 705'), findsOneWidget);
    // Its hour is up: said at the next look.
    // (The look is every 2 s, on the real clock: it started there.)
    fake.helpCanceled = true;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2300)),
    );
    await tester.pump();
    expect(
      find.text('This code has run out. Get a new one to read out.'),
      findsOneWidget,
    );
    fake.helpRefused = 'Help Someone is off on this server.';
    await tester.runAsync(() async {
      await tester.tap(find.text('Get a New Code'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.text('Help Someone is off on this server.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
  });

  testWidgets('an RDP host\'s editor offers Periscope Agent while signed in, '
      'and not once signed out', (tester) async {
    final (server, fake, settings) =
        await tester.runAsync(make) ?? (throw 'no');
    await tester.runAsync(
      () => server.signIn('http://srv:8090', 'jay', 'correct horse battery'),
    );
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: server,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showHostEditor(
                context,
                existing: const Host(
                  id: 'office',
                  label: 'Office PC',
                  address: '192.0.2.10',
                  protocol: Protocol.rdp,
                  port: 3389,
                ),
                agentTip: true,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Add Periscope Agent to This Computer'), findsOneWidget);
    // The session runs out on the server: the tip goes (Add Agent couldn't).
    fake.signedOut = true;
    await tester.runAsync(server.refresh);
    await tester.pumpAndSettle();
    expect(server.needsSignIn, isTrue);
    expect(find.text('Add Periscope Agent to This Computer'), findsNothing);
    // Back again, then signed out here.
    fake.signedOut = false;
    await tester.runAsync(server.refresh);
    await tester.pumpAndSettle();
    expect(find.text('Add Periscope Agent to This Computer'), findsOneWidget);
    await tester.runAsync(server.signOut);
    await tester.pumpAndSettle();
    expect(find.text('Add Periscope Agent to This Computer'), findsNothing);
  });

  testWidgets('the two-step code sends itself on the sixth digit, spaces '
      'and all', (tester) async {
    final (server, fake, settings) =
        await tester.runAsync(make) ?? (throw 'no');
    fake.twoStep = '123456';
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: server,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: const AccountPlace(),
        ),
      ),
    );
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'http://srv:8090');
    await tester.enterText(fields.at(1), 'jay');
    await tester.enterText(fields.at(2), 'correct horse battery');
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.text('Two-Step Verification'), findsOneWidget);

    int logins() =>
        fake.requests.where((r) => r.url.path == '/api/login').length;
    final before = logins();
    // Five digits wait; a wrong sixth sends once, and again only for a
    // new code.
    await tester.enterText(find.byType(TextField), '65432');
    await tester.pump();
    expect(logins(), before);
    await tester.enterText(find.byType(TextField), '654321');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(logins(), before + 1);
    expect(
      find.text("That code isn't right. Try the newest one."),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), '654321');
    await tester.pump();
    expect(logins(), before + 1);

    // Pasted the way an authenticator shows it.
    await tester.enterText(find.byType(TextField), '123 456');
    // The sign-in, then the account's own requests.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(logins(), before + 2);
    expect(find.text('Two-Step Verification'), findsNothing);
    expect(server.signedIn, isTrue);
  });

  test('a pasted setup link is split into the address and the code; '
      'anything else is the address', () {
    expect(
      splitSetupLink(' http://192.0.2.10:28740/setup#k7q2m-x9pda-3rt8c '),
      (address: 'http://192.0.2.10:28740', code: 'K7Q2M-X9PDA-3RT8C'),
    );
    // Behind a proxy, under a path.
    expect(
      splitSetupLink('https://example.com/periscope/setup#K7Q2M-X9PDA-3RT8C'),
      (address: 'https://example.com/periscope', code: 'K7Q2M-X9PDA-3RT8C'),
    );
    for (final plain in <String>[
      'https://remote.example.com:8090/',
      'http://[2001:db8::1]:28740',
      '192.0.2.10:28740',
      'https://example.com/setup',
      'https://example.com/setup#nope',
    ]) {
      expect(splitSetupLink(plain), (address: plain, code: null));
    }
  });

  testWidgets('a pasted setup link offers Set Up This New Server, with the '
      'code in and Your Name next', (tester) async {
    final (server, fake, settings) =
        await tester.runAsync(make) ?? (throw 'no');
    fake.setupNeeded = true;
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: server,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: const AccountPlace(),
        ),
      ),
    );
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'http://srv:8090/setup#K7Q2M-X9PDA-3RT8C',
    );
    // The address is asked what it is a moment after typing stops.
    await tester.pump(const Duration(milliseconds: 700));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    final asked = fake.requests.map((r) => r.url.toString()).toList();
    expect(asked, contains('http://srv:8090/api/setup'));
    await tester.ensureVisible(find.text('Set Up This New Server'));
    await tester.tap(find.text('Set Up This New Server'));
    await tester.pumpAndSettle();
    // The code came with the link: said, as the web's setup page, with
    // Change to see or type it.
    expect(find.text('The setup code came with the link.'), findsOneWidget);
    expect(fieldNamed('Setup Code'), findsNothing);
    expect(
      tester
          .widget<TextField>(fieldNamed('Your Name'))
          .autofocus,
      isTrue,
    );
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    final code = tester.widget<TextField>(
      fieldNamed('Setup Code'),
    );
    expect(code.controller!.text, 'K7Q2M-X9PDA-3RT8C');
    // Where it is, as the web's page says it.
    expect(find.textContaining('docker logs periscope'), findsOneWidget);
  });
  testWidgets('a new server says when it is not encrypted, and starts from a '
      'backup instead, with its code and passphrase', (tester) async {
    final (server, fake, settings) =
        await tester.runAsync(make) ?? (throw 'no');
    fake.setupNeeded = true;
    final file = File('${dir.path}/periscope-backup.db.gz.age')
      ..writeAsStringSync('age-encryption.org/v1');
    var picked = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/file_selector'),
      (call) async {
        if (call.method != 'openFile') return null;
        picked++;
        return <String>[file.path];
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/file_selector'),
        null,
      ),
    );
    // Real file reads, and the restart's wait: pumped until [what] shows
    // (or goes).
    Future<void> until(Finder what, {bool gone = false}) async {
      for (var i = 0; i < 60 && what.evaluate().isEmpty != gone; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: server,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: const AccountPlace(),
        ),
      ),
    );
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'http://198.51.100.20:8090/setup#K7Q2M-X9PDA-3RT8C',
    );
    await tester.pump(const Duration(milliseconds: 700));
    await until(find.text('Set Up This New Server'));
    await tester.ensureVisible(find.text('Set Up This New Server'));
    await tester.ensureVisible(find.text('Set Up This New Server'));
    await tester.tap(find.text('Set Up This New Server'));
    await tester.pumpAndSettle();
    // Plain http to an address on the internet: said, as the web's page
    // (in the setup form itself, not only the sign-in under it).
    expect(
      find.descendant(
        of: find.widgetWithText(AlertDialog, 'Set Up This Server'),
        matching: find.textContaining('Not encrypted:'),
      ),
      findsOneWidget,
    );

    // No code: asked for before any file.
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldNamed('Setup Code'), '');
    await tester.ensureVisible(find.text('Restore from a Backup Instead'));
    await tester.tap(find.text('Restore from a Backup Instead'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the setup code first.'), findsOneWidget);
    expect(picked, 0);

    // A locked backup: its passphrase asked for, and again when wrong.
    await tester.enterText(
      fieldNamed('Setup Code'),
      'k7q2m-x9pda-3rt8c',
    );
    await tester.ensureVisible(find.text('Restore from a Backup Instead'));
    await tester.tap(find.text('Restore from a Backup Instead'));
    await until(find.text('Locked Backup'));
    await tester.pumpAndSettle();
    expect(picked, 1);
    expect(fake.restores.single, (
      'k7q2m-x9pda-3rt8c',
      null,
      'age-encryption.org/v1',
    ));
    final unlock = fieldNamed('Passphrase');
    await tester.enterText(unlock, 'wrong');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
    await until(find.text("That passphrase doesn't open this backup."));
    await tester.pumpAndSettle();
    expect(
      find.text("That passphrase doesn't open this backup."),
      findsOneWidget,
    );
    await tester.enterText(unlock, 'right');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
    // Restored, the server restarts; back, it's signed in to, not set up.
    await until(find.text('Set Up This New Server'), gone: true);
    await until(find.textContaining('The server is back'));
    expect(fake.restores.last.$2, 'right');
    expect(fake.restores, hasLength(3));
    expect(
      find.text(
        'The server is back with the restored data. Sign in again to carry on.',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Set Up This New Server'), findsNothing);
    expect(find.text('Your Name'), findsNothing);
    // Signing in is next, at the same address.
    expect(find.text('Sign In'), findsWidgets);
  });
}
