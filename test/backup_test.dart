import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/backup/backup.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/terminal/known_hosts.dart';
import 'package:periscope/features/terminal/snippets.dart';
import 'package:periscope/features/vault/vault.dart';

/// A stand-in for the Rust cipher: a magic prefix and the password, so a
/// wrong password is still told apart. The real one is tested in Rust.
final _codec = BackupCodec(
  isSealed: (d) => d.length > 4 && utf8.decode(d.sublist(0, 4)) == 'PSCB',
  seal: (pw, plain) async => Uint8List.fromList(<int>[
    ...utf8.encode('PSCB${pw.length.toString().padLeft(2, '0')}$pw'),
    ...plain,
  ]),
  open: (pw, sealed) async {
    final n = int.parse(utf8.decode(sealed.sublist(4, 6)));
    if (utf8.decode(sealed.sublist(6, 6 + n)) != pw) throw StateError('no');
    return sealed.sublist(6 + n);
  },
);

/// One device's worth of stores in its own directory.
class _Device {
  _Device(this.dir)
    : hosts = HostStore(directoryOverride: dir),
      settings = SettingsStore(directoryOverride: dir),
      vault = Vault(),
      known = KnownHosts(directoryOverride: dir),
      certs = KnownHosts.certificates(directoryOverride: dir) {
    keys = KeyStore(vault: vault, directoryOverride: dir);
  }

  final Directory dir;
  final HostStore hosts;
  final SettingsStore settings;
  final Vault vault;
  late final KeyStore keys;
  final KnownHosts known;
  final KnownHosts certs;

  Future<void> load() async {
    await hosts.load();
    await settings.load();
    await keys.load();
  }

  Future<Backup> collect({bool secrets = true, bool settings = true}) =>
      collectBackup(
        hosts: hosts,
        keys: keys,
        vault: vault,
        settings: this.settings,
        includeSecrets: secrets,
        includeSettings: settings,
        knownHosts: known,
        knownCertificates: certs,
      );

  Future<void> restore(
    Backup b, {
    bool replace = false,
    bool settings = true,
  }) => restoreBackup(
    b,
    hosts: hosts,
    keys: keys,
    vault: vault,
    settings: this.settings,
    replace: replace,
    includeSettings: settings,
    knownHosts: known,
    knownCertificates: certs,
  );
}

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('periscope_backup_');
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<_Device> device(String name) async {
    final d = _Device(Directory('${root.path}/$name')..createSync());
    await d.load();
    return d;
  }

  /// The first device: two hosts, one with a password and a key, a trusted
  /// host key and certificate, and some settings.
  Future<_Device> seeded() async {
    final a = await device('a');
    final key = await a.keys.generate('Laptop');
    final pi = await a.hosts.add(
      label: 'Pi',
      address: '10.0.0.5',
      protocol: Protocol.ssh,
      username: 'pi',
      sshKeyId: key.id,
    );
    final office = await a.hosts.add(
      label: 'Office',
      address: '198.51.100.10',
      protocol: Protocol.rdp,
      macAddress: '00:00:5e:00:53:01',
    );
    await a.vault.setPassword(office.id, 'hunter2');
    await a.vault.setKeyPassphrase(pi.id, 'phrase');
    await a.vault.setGatewayPassword(office.id, 'gwpass');
    await a.known.trust('10.0.0.5:22', 'SHA256:abc');
    await a.certs.trust('198.51.100.10:3389', 'aa:bb');
    await a.settings.setAmoled(true);
    await a.settings.setAppLock(true); // device-only; must not travel
    return a;
  }

  test('everything moves to a new device through an encrypted file', () async {
    final a = await seeded();
    final file = await _codec.encode(await a.collect(), 'correct horse');

    // A new phone: nothing in its keychain.
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    final b = await device('b');
    final backup = await _codec.decode(file, 'correct horse');
    await b.restore(backup);

    expect(b.hosts.hosts.map((h) => h.label), <String>['Pi', 'Office']);
    final office = b.hosts.hosts.firstWhere((h) => h.label == 'Office');
    final pi = b.hosts.hosts.firstWhere((h) => h.label == 'Pi');
    expect(office.macAddress, '00:00:5e:00:53:01');
    expect(await b.vault.password(office.id), 'hunter2');
    expect(await b.vault.keyPassphrase(pi.id), 'phrase');
    expect(await b.vault.gatewayPassword(office.id), 'gwpass');
    expect(b.keys.keys.single.label, 'Laptop');
    expect(pi.sshKeyId, b.keys.keys.single.id);
    expect(await b.keys.identities(pi.sshKeyId), isNotNull);
    await b.known.load();
    await b.certs.load();
    expect(b.known.fingerprintFor('10.0.0.5:22'), 'SHA256:abc');
    expect(b.certs.fingerprintFor('198.51.100.10:3389'), 'aa:bb');
    expect(b.settings.amoled, isTrue);
    expect(b.settings.appLock, isFalse, reason: 'the app lock stays behind');
  });

  test(
    'a wrong password is told apart from a file that is not a backup',
    () async {
      final a = await seeded();
      final file = await _codec.encode(await a.collect(), 'right');
      await expectLater(
        _codec.decode(file, 'wrong'),
        throwsA(
          isA<BackupException>().having(
            (e) => e.problem,
            'problem',
            BackupProblem.wrongPassword,
          ),
        ),
      );
      await expectLater(
        _codec.decode(Uint8List.fromList(utf8.encode('[]')), 'right'),
        throwsA(
          isA<BackupException>().having(
            (e) => e.problem,
            'problem',
            BackupProblem.notABackup,
          ),
        ),
      );
    },
  );

  test(
    'without secrets: no passwords, no keys, and hosts drop the key',
    () async {
      final a = await seeded();
      final backup = await a.collect(secrets: false);
      expect(backup.hasSecrets, isFalse);
      expect(backup.keys, isEmpty);

      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      final b = await device('b');
      await b.restore(backup);
      expect(b.keys.keys, isEmpty);
      final pi = b.hosts.hosts.firstWhere((h) => h.label == 'Pi');
      expect(pi.sshKeyId, isNull, reason: 'it would point at nothing');
      expect(await b.vault.password(b.hosts.hosts.last.id), isNull);
    },
  );

  test('merging keeps what is here; replacing does not', () async {
    final a = await seeded();
    final backup = await a.collect();
    final b = await device('b');
    final own = await b.hosts.add(
      label: 'Router',
      address: '198.51.100.1',
      protocol: Protocol.ssh,
    );
    await b.vault.setPassword(own.id, 'routerpw');

    await b.restore(backup);
    expect(b.hosts.hosts.map((h) => h.label), <String>['Router', 'Pi', 'Office']);

    // Restoring the same backup again changes nothing: same ids.
    await b.restore(backup);
    expect(b.hosts.hosts, hasLength(3));

    await b.restore(backup, replace: true);
    expect(b.hosts.hosts.map((h) => h.label), <String>['Pi', 'Office']);
    expect(await b.vault.password(own.id), isNull, reason: 'its host is gone');
  });

  test('snippets travel with the backup', () async {
    final a = await seeded();
    final mine = SnippetStore(directoryOverride: a.dir);
    await mine.load();
    await mine.add('Logs', 'journalctl -f');
    final backup = await collectBackup(
      hosts: a.hosts,
      keys: a.keys,
      vault: a.vault,
      settings: a.settings,
      includeSecrets: false,
      includeSettings: false,
      knownHosts: a.known,
      knownCertificates: a.certs,
      snippets: mine,
    );
    final file = await _codec.encode(backup, 'pw');
    final b = await device('b');
    final theirs = SnippetStore(directoryOverride: b.dir);
    await theirs.load();
    await restoreBackup(
      await _codec.decode(file, 'pw'),
      hosts: b.hosts,
      keys: b.keys,
      vault: b.vault,
      settings: b.settings,
      replace: false,
      includeSettings: false,
      knownHosts: b.known,
      knownCertificates: b.certs,
      snippets: theirs,
    );
    expect(theirs.snippets.single.command, 'journalctl -f');
  });

  test('settings only when asked for', () async {
    final a = await seeded();
    final backup = await a.collect();
    final b = await device('b');
    await b.restore(backup, settings: false);
    expect(b.settings.amoled, isFalse);
  });

  test('a backup from a newer Periscope is refused, not misread', () {
    expect(
      () => Backup.fromJson(<String, Object?>{
        'format': Backup.format,
        'version': Backup.version + 1,
      }),
      throwsA(
        isA<BackupException>().having(
          (e) => e.problem,
          'problem',
          BackupProblem.tooNew,
        ),
      ),
    );
  });

  test('a file from a newer Periscope says Update, not wrong password', () async {
    // The Rust core's header: "PSCB", then its format byte.
    final codec = BackupCodec(
      isSealed: (d) => d.length > 4 && utf8.decode(d.sublist(0, 4)) == 'PSCB',
      open: (_, _) async => throw StateError('the tag never matches'),
      isTooNew: BackupCodec.formatTooNew,
    );
    final newer = Uint8List.fromList(<int>[
      ...utf8.encode('PSCB'),
      2,
      ...List<int>.filled(80, 0),
    ]);
    final current = Uint8List.fromList(<int>[
      ...utf8.encode('PSCB'),
      1,
      ...List<int>.filled(80, 0),
    ]);
    // Told before any password is asked for.
    expect(codec.isTooNew(newer), isTrue);
    expect(codec.isTooNew(current), isFalse);
    await expectLater(
      codec.decode(newer, 'any password'),
      throwsA(
        isA<BackupException>().having(
          (e) => e.problem,
          'problem',
          BackupProblem.tooNew,
        ),
      ),
    );
  });
}
