import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/server/provider_logo.dart';
import 'package:periscope/features/vault/vault.dart';

void main() {
  testWidgets('a known logo draws and an unknown one does not', (tester) async {
    expect(providerLogo(null), isNull);
    expect(providerLogo('../../etc'), isNull);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: providerLogo('authentik'))),
    );
    expect(find.byType(SvgPicture), findsOneWidget);
  });

  test('every logo the server can name is bundled', () {
    final server = File('rust/crates/periscope-server/src/oidc.rs')
        .readAsStringSync();
    final names = RegExp(r'\("[a-z0-9]+", "([a-z0-9-]+)"\),')
        .allMatches(
          server.substring(server.indexOf('fn logo_for')).split('\n}\n').first,
        )
        .map((m) => m.group(1)!)
        .toSet();
    expect(names, isNotEmpty);
    for (final n in names) {
      expect(File('assets/sso/$n.svg').existsSync(), isTrue, reason: n);
    }
  });

  test('the logo name comes through the sign-in options', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    final dir = Directory.systemTemp.createTempSync('periscope-logo');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    final server = PeriscopeServer(
      settings: settings,
      vault: Vault(),
      client: MockClient(
        (r) async => http.Response(
          jsonEncode({
            'providers': [
              {'id': 1, 'name': 'Authentik', 'logo': 'authentik'},
              {'id': 2, 'name': 'Mine'},
            ],
            'password_login': true,
          }),
          200,
        ),
      ),
    );
    final options = await server.signInOptions('https://s.example.com');
    expect(options!.providers.map((p) => p.logo), ['authentik', null]);
  });
}
