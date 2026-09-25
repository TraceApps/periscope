import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/terminal/known_hosts.dart';
import 'package:periscope/features/terminal/ssh_client_service.dart';
import 'package:periscope/features/vault/vault.dart';

/// Against a real OpenSSH server (see test/fixtures/sshd). Skipped unless
/// PERISCOPE_SSHD points at one, so the normal suite needs no Docker.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final target = Platform.environment['PERISCOPE_SSHD'];
  final skip = target == null ? 'set PERISCOPE_SSHD=host:port to run' : false;

  test('a key installed by password then signs in on its own', () async {
    final parts = target!.split(':');
    final host = parts.first;
    final port = int.parse(parts.last);

    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    final dir = Directory.systemTemp.createTempSync('periscope-sshd');
    addTearDown(() => dir.deleteSync(recursive: true));
    final keys = KeyStore(vault: Vault(), directoryOverride: dir);
    final known = KnownHosts(directoryOverride: dir);
    const ssh = SshClientService();

    Future<SshConnectResult> open({String? password, String? keyId}) async {
      var r = await ssh.openClient(
        host: host,
        port: port,
        username: 'periscope',
        knownHosts: known,
        password: password,
        identities: await keys.identities(keyId),
      );
      if (r is SshHostKeyUnknown) {
        await known.trust(r.endpoint, r.fingerprint);
        r = await ssh.openClient(
          host: host,
          port: port,
          username: 'periscope',
          knownHosts: known,
          password: password,
          identities: await keys.identities(keyId),
        );
      }
      return r;
    }

    final key = await keys.generate('Loopback Test');

    // Before installing, the key alone is refused and says so.
    final refused = await open(keyId: key.id);
    expect(refused, isA<SshNeedsPassword>());
    expect((refused as SshNeedsPassword).keyRejected, isTrue);

    final withPassword = await open(password: 'periscope');
    expect(withPassword, isA<SshClientOpen>());
    final client = (withPassword as SshClientOpen).client;
    expect(await ssh.installKey(client, key.publicKey), isNull);
    // Installing twice must not duplicate the line.
    expect(await ssh.installKey(client, key.publicKey), isNull);
    final listing = String.fromCharCodes(
      await client.run(
        'cat ~/.ssh/authorized_keys; stat -c %a ~/.ssh ~/.ssh/authorized_keys',
      ),
    );
    client.close();
    expect(
      RegExp(RegExp.escape(key.publicKey)).allMatches(listing),
      hasLength(1),
    );
    expect(listing, contains('700'));
    expect(listing, contains('600'));

    final withKey = await open(keyId: key.id);
    expect(withKey, isA<SshClientOpen>());

    // No key chosen for the host: the saved keys are offered anyway, as ssh
    // offers ~/.ssh, so a server that takes only keys still lets it in.
    final unchosen = await open();
    expect(unchosen, isA<SshClientOpen>());
    (unchosen as SshClientOpen).client.close();
    (withKey as SshClientOpen).client.close();
  }, skip: skip);
}
