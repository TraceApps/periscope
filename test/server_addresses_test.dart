import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/server/server_addresses.dart';
import 'package:periscope/features/server/server_banner.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late SettingsStore settings;
  late PeriscopeServer server;
  var homeUp = true;
  var unauthorized = false;
  final asked = <String>[];

  setUp(() async {
    homeUp = true;
    unauthorized = false;
    asked.clear();
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'app.server.token': 'tok',
    });
    dir = Directory.systemTemp.createTempSync('periscope-addr');
    settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    await settings.setServerAccount(
      url: 'http://192.168.1.10:8080',
      username: 'jay',
      name: 'Jay',
    );
    server = PeriscopeServer(
      settings: settings,
      vault: Vault(),
      client: MockClient((r) async {
        asked.add('${r.url.origin}${r.url.path}');
        if (r.url.host == '192.168.1.10' && !homeUp) {
          throw const SocketException('no route');
        }
        if (r.url.path == '/api/setup') {
          return http.Response(jsonEncode({'needed': false}), 200);
        }
        if (unauthorized && r.url.path == '/api/devices') {
          return http.Response(jsonEncode({'error': 'Sign in first.'}), 401);
        }
        if (r.url.path == '/api/devices') {
          return http.Response(jsonEncode({'devices': []}), 200);
        }
        return http.Response(jsonEncode({'role': 'member'}), 200);
      }),
    );
    await server.load();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('with one address nothing is chosen or asked', () async {
    expect(server.hasBothAddresses, isFalse);
    await server.resolveAddress(force: true);
    expect(asked.where((a) => a.endsWith('/api/setup')), isEmpty);
    expect(server.url, 'http://192.168.1.10:8080');
  });

  test('home when it answers, remote when it does not, and back', () async {
    await server.setAddresses(
      home: 'http://192.168.1.10:8080',
      remote: 'periscope.example.com',
    );
    expect(settings.serverRemoteUrl, 'https://periscope.example.com');
    expect(server.onHome, isTrue);
    expect(server.url, 'http://192.168.1.10:8080');

    // Away: the home address doesn't answer.
    homeUp = false;
    await server.resolveAddress(force: true);
    expect(server.onHome, isFalse);
    expect(server.url, 'https://periscope.example.com');

    // Back in the door.
    homeUp = true;
    await server.resolveAddress(force: true);
    expect(server.onHome, isTrue);
  });

  test('a blank home address leaves the remote one alone', () async {
    await server.setAddresses(home: '  ', remote: 'periscope.example.com');
    expect(server.hasBothAddresses, isFalse);
    expect(server.url, 'https://periscope.example.com');
  });

  test('what is kept per server survives the address change', () async {
    await settings.setSyncFor('http://192.168.1.10:8080');
    await server.setAddresses(
      home: 'http://192.168.1.10:8080',
      remote: 'periscope.example.com',
    );
    expect(settings.syncFor, settings.serverKey);
    expect(settings.serverKey, 'https://periscope.example.com');
    // Moving between the two doesn't change the key.
    homeUp = false;
    await server.resolveAddress(force: true);
    expect(settings.serverKey, 'https://periscope.example.com');
  });

  test('signing in somewhere else forgets the addresses', () async {
    await server.setAddresses(
      home: 'http://192.168.1.10:8080',
      remote: 'periscope.example.com',
    );
    await settings.setServerAccount(
      url: 'https://other.example.com',
      username: 'jay',
      name: 'Jay',
    );
    expect(settings.serverHomeUrl, isNull);
    expect(settings.serverRemoteUrl, isNull);
  });

  test('which addresses are plainly a home network', () {
    for (final home in [
      'http://192.168.1.10:8080',
      'http://198.51.100.5',
      'http://172.20.0.3:1',
      'http://nas.local',
      'http://periscope',
    ]) {
      expect(looksLikeHome(home), isTrue, reason: home);
    }
    for (final away in [
      'https://periscope.example.com',
      'https://8.8.8.8',
      'http://172.32.0.1',
    ]) {
      expect(looksLikeHome(away), isFalse, reason: away);
    }
  });

  testWidgets('the pill says Home or Remote, and only with both', (
    tester,
  ) async {
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: ServerAddressPill(server)),
        ),
      );
    }

    await show();
    expect(find.text('Home'), findsNothing);
    expect(find.text('Remote'), findsNothing);

    await tester.runAsync(
      () => server.setAddresses(
        home: 'http://192.168.1.10:8080',
        remote: 'periscope.example.com',
      ),
    );
    await tester.pump();
    expect(find.text('Home'), findsOneWidget);

    homeUp = false;
    await tester.runAsync(() => server.resolveAddress(force: true));
    await tester.pump();
    expect(find.text('Remote'), findsOneWidget);
  });

  testWidgets('the host list says so only when the server is a problem', (
    tester,
  ) async {
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: ServerStatusBanner(server)),
        ),
      );
    }

    await tester.runAsync(server.refresh);
    await show();
    expect(find.text('Sign In Again'), findsNothing);

    unauthorized = true;
    await tester.runAsync(server.refresh);
    await tester.pump();
    expect(server.needsSignIn, isTrue);
    expect(find.text('Sign In Again'), findsOneWidget);
    expect(find.textContaining('signed this device out'), findsOneWidget);
  });
}
