import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/vault/vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(PeriscopeServer, List<http.Request>)> make(
    http.Response Function(http.Request r) answer,
  ) async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'app.server.token': 'tok',
    });
    final dir = Directory.systemTemp.createTempSync('periscope-sync');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    await settings.setServerAccount(
      url: 'https://s.example.com',
      username: 'jay',
      name: 'Jay',
    );
    final seen = <http.Request>[];
    final server = PeriscopeServer(
      settings: settings,
      vault: Vault(),
      client: MockClient((r) async {
        seen.add(r);
        if (r.url.path == '/api/me') {
          return http.Response(
            jsonEncode({'username': 'jay', 'name': 'Jay', 'role': 'member'}),
            200,
          );
        }
        if (r.url.path == '/api/devices') {
          return http.Response(jsonEncode({'devices': []}), 200);
        }
        return answer(r);
      }),
    );
    await server.load();
    return (server, seen);
  }

  test('what the server keeps is read, newest first', () async {
    final (server, _) = await make(
      (r) => http.Response(
        jsonEncode({
          'max_bytes': 8000000,
          'versions': [
            {'version': 3, 'at': 1790000000, 'device': 'Pixel', 'size': 1200},
            {'version': 2, 'at': 1789990000, 'device': 'Laptop', 'size': 1100},
          ],
        }),
        200,
      ),
    );
    final status = await server.syncStatus();
    expect(status!.latest!.version, 3);
    expect(status.latest!.device, 'Pixel');
    expect(status.versions.length, 2);
  });

  test('a server that does not sync says so with null', () async {
    final (server, _) = await make((r) => http.Response('{}', 404));
    expect(await server.syncStatus(), isNull);
  });

  test('a push names the version it was made from and the device', () async {
    final (server, seen) = await make(
      (r) => http.Response(jsonEncode({'version': 4}), 200),
    );
    final v = await server.syncPush(
      Uint8List.fromList([1, 2, 3]),
      base: 3,
      device: 'Pixel',
    );
    expect(v, 4);
    final put = seen.lastWhere((r) => r.method == 'PUT');
    expect(put.url.queryParameters, {'base': '3', 'device': 'Pixel'});
    expect(put.bodyBytes, [1, 2, 3]);
  });

  test(
    'a push from an out-of-date copy is a conflict with what is there',
    () async {
      final (server, _) = await make(
        (r) => http.Response(
          jsonEncode({
            'error': 'Another device has synced since.',
            'versions': [
              {'version': 7, 'at': 1790000000, 'device': 'Laptop', 'size': 5},
            ],
          }),
          409,
        ),
      );
      await expectLater(
        server.syncPush(Uint8List.fromList([1]), base: 3, device: 'Pixel'),
        throwsA(
          isA<SyncConflict>().having(
            (c) => c.status.latest!.device,
            'device',
            'Laptop',
          ),
        ),
      );
    },
  );
}
