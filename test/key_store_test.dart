import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/vault/vault.dart';

/// Interop is checked against the real OpenSSH tools where they exist, since
/// "our key works with our parser" proves nothing about a real server.
final bool _haveSshKeygen =
    Process.runSync('which', <String>['ssh-keygen']).exitCode == 0;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late KeyStore store;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    dir = Directory.systemTemp.createTempSync('periscope-keys');
    store = KeyStore(vault: Vault(), directoryOverride: dir);
    await store.load();
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Future<String> sshKeygen(List<String> args) async {
    final r = await Process.run('ssh-keygen', args);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return (r.stdout as String).trim();
  }

  test('a generated key can sign and survives a reload', () async {
    final key = await store.generate('Laptop');
    expect(key.type, 'ssh-ed25519');
    expect(key.publicKey, startsWith('ssh-ed25519 AAAA'));
    expect(key.publicKey, endsWith(' Laptop'));
    expect(key.fingerprint, startsWith('SHA256:'));

    final reloaded = KeyStore(vault: Vault(), directoryOverride: dir);
    await reloaded.load();
    expect(reloaded.keys.single.fingerprint, key.fingerprint);
    final ids = await reloaded.identities(key.id);
    expect(ids, isNotNull);
    expect(ids!.single.sign(Uint8List.fromList(<int>[1, 2, 3])), isNotNull);
  });

  test('OpenSSH reads a generated key and agrees on its fingerprint', () async {
    final key = await store.generate('Desk Key');
    final pem = await Vault().sshKey(key.id);
    final file = File('${dir.path}/id_test')..writeAsStringSync(pem!);
    await Process.run('chmod', <String>['600', file.path]);

    final derived = await sshKeygen(<String>['-y', '-f', file.path]);
    // Same type and key blob; OpenSSH prints its own comment.
    expect(derived.split(' ').take(2), key.publicKey.split(' ').take(2));

    final printed = await sshKeygen(<String>['-l', '-f', file.path]);
    expect(printed, contains(key.fingerprint));
  }, skip: _haveSshKeygen ? false : 'ssh-keygen not installed');

  for (final type in <String>['ed25519', 'rsa', 'ecdsa']) {
    test('imports an encrypted $type key made by OpenSSH', () async {
      final path = '${dir.path}/id_$type';
      await sshKeygen(<String>[
        '-q',
        '-t',
        type,
        '-N',
        'hunter2',
        '-C',
        'src',
        '-f',
        path,
      ]);
      final pem = File(path).readAsStringSync();

      await expectLater(
        store.import('Imported', pem),
        throwsA(
          isA<KeyImportException>().having(
            (e) => e.needsPassphrase,
            'needs passphrase',
            isTrue,
          ),
        ),
      );
      await expectLater(
        store.import('Imported', pem, passphrase: 'wrong'),
        throwsA(isA<KeyImportException>()),
      );

      final key = await store.import('Imported', pem, passphrase: 'hunter2');
      final printed = await sshKeygen(<String>['-l', '-f', '$path.pub']);
      expect(printed, contains(key.fingerprint));
      expect(await store.identities(key.id), isNotNull);
    }, skip: _haveSshKeygen ? false : 'ssh-keygen not installed');
  }

  test('rejects text that is not a private key', () async {
    await expectLater(
      store.import('Oops', 'ssh-ed25519 AAAAC3Nza... me@host'),
      throwsA(isA<KeyImportException>()),
    );
    expect(store.keys, isEmpty);
  });

  test('deleting a key removes the private half too', () async {
    final key = await store.generate('Temp');
    await store.delete(key.id);
    expect(store.keys, isEmpty);
    expect(await Vault().sshKey(key.id), isNull);
    expect(await store.identities(key.id), isNull);
  });

  test('with no key chosen, every saved key is offered, up to five', () async {
    expect(await store.identities(null), isNull, reason: 'none saved yet');
    for (var i = 0; i < 7; i++) {
      await store.generate('Key $i');
    }
    final offered = await store.identities(null);
    expect(offered, hasLength(5));
    // A chosen key goes first, and the others still follow it.
    final last = store.keys.last;
    final chosen = await store.identities(last.id);
    expect(chosen, hasLength(5));
    expect(
      chosen!.first.toPublicKey().encode(),
      isNot(offered!.first.toPublicKey().encode()),
    );
  });

  test('comments stay a single token', () async {
    final key = await store.generate('My Work Laptop');
    expect(key.publicKey.split(' ').last, 'My-Work-Laptop');
  });
}
