import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/vault/vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an invite link is taken apart wherever it sits in the text', () {
    final l = InviteLink.parse(
      'Join us: https://p.example.com/invite/AbC_123-x thanks',
    );
    expect(l?.base, 'https://p.example.com');
    expect(l?.token, 'AbC_123-x');
    expect(InviteLink.parse('https://p.example.com/other'), isNull);
    expect(InviteLink.parse('nonsense'), isNull);
    // A reset link, as the server mails it and an admin hands it over.
    final r = InviteLink.parse(
      'Reset it here: https://p.example.com/reset/Ab3_x-9 (works for an hour)',
    );
    expect(r?.base, 'https://p.example.com');
    expect(r?.token, 'Ab3_x-9');
  });

  Future<(PeriscopeServer, List<http.Request>)> make() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    final dir = Directory.systemTemp.createTempSync('periscope-join');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    final seen = <http.Request>[];
    final server = PeriscopeServer(
      settings: settings,
      vault: Vault(),
      client: MockClient((r) async {
        seen.add(r);
        final path = r.url.path;
        if (path == '/api/setup' && r.method == 'GET') {
          return http.Response(
            jsonEncode({'needed': true, 'strong_passwords': true}),
            200,
          );
        }
        if (path == '/api/setup') {
          return http.Response(jsonEncode({'ok': true, 'token': 't1'}), 200);
        }
        if (path == '/api/invite/tok1' && r.method == 'GET') {
          return http.Response(
            jsonEncode({
              'kind': 'invite',
              'by': 'Jay',
              'usable': true,
              'used': false,
              'role': 'admin',
              'expires': 1790600000,
            }),
            200,
          );
        }
        if (path == '/api/invite/tok1') {
          return http.Response(jsonEncode({'ok': true, 'token': 't2'}), 200);
        }
        if (path == '/api/me') {
          return http.Response(
            jsonEncode({'username': 'vic', 'name': 'Vic', 'role': 'member'}),
            200,
          );
        }
        return http.Response(jsonEncode({'devices': []}), 200);
      }),
    );
    await server.load();
    return (server, seen);
  }

  test(
    'a new server is recognised and its first account is made as an app',
    () async {
      final (server, seen) = await make();
      expect(await server.setupNeeded('https://s.example.com'), isTrue);
      await server.setUp(
        'https://s.example.com',
        code: 'ABCDE',
        name: 'Jay',
        username: 'jay',
        password: 'long enough pw 1',
      );
      final post = seen.firstWhere(
        (r) => r.method == 'POST' && r.url.path == '/api/setup',
      );
      final sent = jsonDecode(post.body) as Map;
      expect(sent['app'], true);
      expect(sent['code'], 'ABCDE');
      expect(server.signedIn, isTrue);
    },
  );

  test('an invite is read, then used, and signs in', () async {
    final (server, seen) = await make();
    final link = await server.inviteInfo('https://s.example.com/invite/tok1');
    expect(link.kind, 'invite');
    expect(link.by, 'Jay');
    expect(link.usable, isTrue);
    // An admin's invite, and when it stops working, as the web's page
    // says both.
    expect(link.role, 'admin');
    expect(link.expires, 1790600000);
    await server.acceptInvite(
      link,
      name: 'Vic',
      username: 'vic',
      password: 'long enough pw 1',
    );
    final post = seen.firstWhere(
      (r) => r.method == 'POST' && r.url.path == '/api/invite/tok1',
    );
    final sent = jsonDecode(post.body) as Map;
    expect(sent['username'], 'vic');
    expect(sent['app'], true);
    expect(server.signedIn, isTrue);
  });

  test('whether a server holds out for strong passwords is asked up front, '
      'for the hint', () async {
    final (server, _) = await make();
    expect(await server.strongPasswords('https://s.example.com'), isTrue);
  });
}
