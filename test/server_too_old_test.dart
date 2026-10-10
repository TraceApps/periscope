// A server from before a feature answers its own "no such page": the app
// says to update the server, not "The server answered 404."
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an older server: update it; a missing thing: what the server said', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{'server.token': 't0k3n'});
    final dir = Directory.systemTemp.createTempSync('periscope-too-old');
    addTearDown(() => dir.deleteSync(recursive: true));
    final client = MockClient((r) async {
      final json = <String, String>{'content-type': 'application/json'};
      switch (r.url.path) {
        case '/api/setup':
          return http.Response('{"needed":false,"name":"Home Lab"}', 200, headers: json);
        case '/api/me':
          return http.Response('{"id":1,"name":"Jay","username":"jay","role":"admin"}', 200, headers: json);
        case '/api/devices':
          return http.Response('{"devices":[]}', 200, headers: json);
        case '/api/devices/9':
          return http.Response('{"error":"That computer isn\'t here any more."}', 404, headers: json);
      }
      if (r.url.path == '/api/through-a-proxy') {
        return http.Response('<html><body>404 Not Found</body></html>', 404);
      }
      // What the server's web interface answers for any other /api path.
      return http.Response('Not found', 404);
    });
    final settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    final server = PeriscopeServer(settings: settings, vault: Vault(), client: client);
    await server.load();
    await server.signInWithToken('http://srv', 't0k3n');

    await expectLater(
      server.api('GET', '/backups'),
      throwsA(isA<ServerException>().having((e) => e.message, 'message', tr.serverTooOld)),
    );
    await expectLater(
      server.api('GET', '/through-a-proxy'),
      throwsA(isA<ServerException>().having((e) => e.message, 'message', tr.serverAnswered(404))),
    );
    await expectLater(
      server.api('GET', '/devices/9'),
      throwsA(isA<ServerException>().having((e) => e.message, 'message', "That computer isn't here any more.")),
    );
  });
}
