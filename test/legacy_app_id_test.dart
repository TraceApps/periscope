import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/platform/legacy_app_id.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory oldDir;
  late Directory newDir;

  setUp(() {
    root = Directory.systemTemp.createTempSync('periscope-appid');
    oldDir = Directory('${root.path}/app.periscope.periscope')..createSync();
    newDir = Directory('${root.path}/app.periscope.remote');
    File('${oldDir.path}/hosts.json').writeAsStringSync('[{"id":"a"}]');
    Directory('${oldDir.path}/previews').createSync();
    File('${oldDir.path}/previews/a.png').writeAsStringSync('png');
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> run({String? secrets}) => migrateLegacyAppId(
    newDirectory: newDir,
    oldDirectory: oldDir,
    legacySecrets: () async => secrets,
    storage: const FlutterSecureStorage(),
  );

  test(
    'hosts, settings and saved passwords come across; old ones stay',
    () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'host.b.password': 'already here',
      });
      await run(
        secrets: jsonEncode(<String, String>{
          'host.a.password': 'from before',
          'host.b.password': 'older',
        }),
      );
      expect(
        File('${newDir.path}/hosts.json').readAsStringSync(),
        '[{"id":"a"}]',
      );
      expect(File('${newDir.path}/previews/a.png').existsSync(), isTrue);
      const store = FlutterSecureStorage();
      expect(await store.read(key: 'host.a.password'), 'from before');
      expect(
        await store.read(key: 'host.b.password'),
        'already here',
        reason: 'a value of its own is never replaced',
      );
      // Copied, not moved.
      expect(File('${oldDir.path}/hosts.json').existsSync(), isTrue);
    },
  );

  test('once only, and never over data the new place has', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    newDir.createSync();
    File('${newDir.path}/hosts.json').writeAsStringSync('[]');
    await run();
    expect(File('${newDir.path}/hosts.json').readAsStringSync(), '[]');

    // Marked done: later changes to the old place are not picked up.
    File('${newDir.path}/hosts.json').deleteSync();
    await run(secrets: jsonEncode(<String, String>{'k': 'v'}));
    expect(File('${newDir.path}/hosts.json').existsSync(), isFalse);
    expect(await const FlutterSecureStorage().read(key: 'k'), isNull);
  });
}
