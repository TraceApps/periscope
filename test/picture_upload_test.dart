import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/previews/png.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/vault/vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('an RGBA picture becomes a small PNG', (tester) async {
    final rgba = Uint8List(640 * 360 * 4);
    for (var i = 0; i < rgba.length; i += 4) {
      rgba[i] = 30;
      rgba[i + 1] = 90;
      rgba[i + 2] = 160;
      rgba[i + 3] = 255;
    }
    final png = await tester.runAsync(() => pngFromRgba(rgba, 640, 360));
    expect(png, isNotNull);
    // The PNG signature.
    expect(png!.sublist(0, 4), [0x89, 0x50, 0x4e, 0x47]);
    expect(png.length, lessThan(100000));
    expect(
      await tester.runAsync(() => pngFromRgba(Uint8List(3), 640, 360)),
      isNull,
    );
  });

  test('a blank frame is told from a dark screen', () {
    final black = Uint8List(64 * 36 * 4);
    for (var i = 3; i < black.length; i += 4) {
      black[i] = 255;
    }
    expect(isBlankPicture(black), isTrue);
    expect(isBlankPicture(Uint8List(64 * 36 * 4)), isTrue); // transparent
    // A dark desktop with a few lit windows still counts as a picture.
    final dark = Uint8List.fromList(black);
    for (var i = 0; i < dark.length; i += 4 * 20) {
      dark[i] = 90;
      dark[i + 1] = 90;
      dark[i + 2] = 120;
    }
    expect(isBlankPicture(dark), isFalse);
  });

  testWidgets('a tall noisy screen is held to a box and a byte budget', (
    tester,
  ) async {
    final rgba = Uint8List(1200 * 3000 * 4);
    var x = 12345;
    for (var i = 0; i < rgba.length; i++) {
      x = (x * 1103515245 + 12345) & 0x7fffffff;
      rgba[i] = i % 4 == 3 ? 255 : (x >> 16) & 255;
    }
    final png = await tester.runAsync(() => pngFromRgba(rgba, 1200, 3000));
    expect(png, isNotNull);
    expect(png!.length, lessThanOrEqualTo(280000));
    // Noise can't be made small enough: none is better than one refused.
    final tiny = await tester.runAsync(
      () => pngFromRgba(rgba, 1200, 3000, maxBytes: 100),
    );
    expect(tiny, isNull);
  });

  test('the picture goes to the computer\'s page on the server', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'app.server.token': 'tok',
    });
    final dir = Directory.systemTemp.createTempSync('periscope-pic');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    await settings.setServerAccount(
      url: 'https://s.example.com',
      username: 'jay',
      name: 'Jay',
    );
    http.Request? put;
    final server = PeriscopeServer(
      settings: settings,
      vault: Vault(),
      client: MockClient((r) async {
        if (r.method == 'PUT') put = r;
        if (r.url.path == '/api/me') {
          return http.Response(
            '{"username":"jay","name":"Jay","role":"member"}',
            200,
          );
        }
        if (r.url.path == '/api/devices') {
          return http.Response('{"devices":[]}', 200);
        }
        return http.Response('{"kept":true}', 200);
      }),
    );
    await server.load();
    await server.uploadPicture(
      12,
      Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 1]),
    );
    expect(put!.url.path, '/api/devices/12/picture');
    expect(put!.headers['Content-Type'], 'image/png');
    expect(put!.headers['Authorization'], contains('tok'));
  });
}
