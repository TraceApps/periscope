import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/backup/backup.dart';
import 'package:periscope/features/backup/sync_service.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/terminal/known_hosts.dart';
import 'package:periscope/features/terminal/snippets.dart';
import 'package:periscope/features/vault/vault.dart';

/// Several devices syncing through one server, each with its own keychain,
/// over many rounds: what one device does (or can't see) never costs another
/// its keys, key links, passwords or hosts.

/// A stand-in for the Rust cipher (the real one is tested in Rust).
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

/// Each device's own keychain (the plugin's mock is one store for all).
class _Keychain implements FlutterSecureStorage {
  _Keychain(this.values);
  final Map<String, String> values;

  @override
  dynamic noSuchMethod(Invocation i) {
    final key = i.namedArguments[#key] as String?;
    switch (i.memberName) {
      case #read:
        return Future<String?>.value(values[key]);
      case #write:
        final v = i.namedArguments[#value] as String?;
        if (v == null) {
          values.remove(key);
        } else {
          values[key!] = v;
        }
        return Future<void>.value();
      case #delete:
        values.remove(key);
        return Future<void>.value();
      case #deleteAll:
        values.clear();
        return Future<void>.value();
      case #containsKey:
        return Future<bool>.value(values.containsKey(key));
      case #readAll:
        return Future<Map<String, String>>.value(Map.of(values));
    }
    return super.noSuchMethod(i);
  }
}

/// The server's side of /api/me/sync, in memory, as sync.rs does it: the
/// versions, the data epoch (a restore makes a new one), the delete mark and
/// the last passphrase change.
class _Cloud {
  List<(int, Uint8List, String)> versions = [];
  String epoch = 'epoch-1';
  String mark = '';
  Map<String, Object?>? rekeyed;
  int pushes = 0;

  http.Response answer(http.Request r) {
    if (r.url.path == '/api/me') {
      return http.Response(
        jsonEncode({'username': 'jay', 'name': 'Jay', 'role': 'member'}),
        200,
      );
    }
    if (r.url.path == '/api/devices') {
      return http.Response(jsonEncode({'devices': []}), 200);
    }
    if (r.url.path == '/api/me/sync' && r.method == 'GET') {
      return http.Response(jsonEncode(status()), 200);
    }
    if (r.url.path == '/api/me/sync' && r.method == 'DELETE') {
      versions = [];
      mark = 'mark-${DateTime.now().microsecondsSinceEpoch}';
      rekeyed = null;
      return http.Response(jsonEncode({'ok': true, 'mark': mark}), 200);
    }
    if (r.url.path == '/api/me/sync' && r.method == 'PUT') {
      final q = r.url.queryParameters;
      if (q['mark'] != null && q['mark'] != mark) {
        return http.Response(jsonEncode({'deleted': true}), 410);
      }
      final base = int.parse(q['base'] ?? '0');
      final latest = versions.isEmpty ? 0 : versions.last.$1;
      if (base != latest || (q['epoch'] != null && q['epoch'] != epoch)) {
        return http.Response(jsonEncode(status()), 409);
      }
      pushes++;
      versions.add((latest + 1, r.bodyBytes, q['device'] ?? ''));
      if (versions.length > 5) versions.removeAt(0);
      if (q['rekey'] == '1') {
        rekeyed = {
          'version': latest + 1,
          'at': 1790000000,
          'device': q['device'],
          'size': 0,
        };
      }
      return http.Response(jsonEncode({'version': latest + 1}), 200);
    }
    if (r.url.path.startsWith('/api/me/sync/')) {
      final which = r.url.pathSegments.last;
      final v = which == 'latest'
          ? versions.last
          : versions.firstWhere((v) => '${v.$1}' == which);
      return http.Response.bytes(v.$2, 200);
    }
    return http.Response('{}', 404);
  }

  Map<String, Object?> status() => {
    'max_bytes': 8000000,
    'epoch': epoch,
    'mark': mark,
    'rekeyed': rekeyed,
    'versions': [
      for (final v in versions.reversed)
        {
          'version': v.$1,
          'at': 1790000000,
          'device': v.$3,
          'size': v.$2.length,
        },
    ],
  };

  /// What a restore of the server from a backup does to this: the versions
  /// as they were then, and a new epoch.
  (List<(int, Uint8List, String)>, String) snapshot() =>
      (List.of(versions), mark);
  void restore((List<(int, Uint8List, String)>, String) then) {
    versions = List.of(then.$1);
    mark = then.$2;
    epoch = 'epoch-${DateTime.now().microsecondsSinceEpoch}';
  }
}

const _passphrase = 'a sync passphrase';

class _Device {
  _Device(this.name, _Cloud cloud, {required this.secrets})
    : dir = Directory.systemTemp.createTempSync('periscope-sync3-$name'),
      keychain = <String, String>{
        'app.server.token': 'tok',
        'app.$syncPassphraseSecret': _passphrase,
      } {
    vault = Vault(storage: _Keychain(keychain));
    hosts = HostStore(directoryOverride: dir);
    settings = SettingsStore(directoryOverride: dir);
    keys = KeyStore(vault: vault, directoryOverride: dir);
    snippets = SnippetStore(directoryOverride: dir);
    server = PeriscopeServer(
      settings: settings,
      vault: vault,
      client: MockClient((r) async => cloud.answer(r)),
    );
  }

  final String name;
  final bool secrets;
  final Directory dir;
  final Map<String, String> keychain;
  late final Vault vault;
  late final HostStore hosts;
  late final SettingsStore settings;
  late final KeyStore keys;
  late final SnippetStore snippets;
  late final PeriscopeServer server;
  late final SyncService sync;

  Future<void> start() async {
    await settings.load();
    await hosts.load();
    await snippets.load();
    await settings.setServerAccount(
      url: 'https://s.example.com',
      username: 'jay',
      name: 'Jay',
    );
    await server.load();
    await settings.setSyncAuto(true);
    await settings.setSyncSecrets(secrets);
    sync = SyncService(
      server: server,
      hosts: hosts,
      keys: keys,
      snippets: snippets,
      vault: vault,
      settings: settings,
      codec: _codec,
      knownHosts: KnownHosts(directoryOverride: dir),
      knownCertificates: KnownHosts.certificates(directoryOverride: dir),
      directoryOverride: dir,
      deviceName: name,
    );
  }

  Future<void> syncNow() async {
    await sync.syncNow();
    expect(sync.error, isNull, reason: '$name: ${sync.error}');
  }

  Future<Host> add(String label, {String? keyId}) => hosts.add(
    label: label,
    address: '192.0.2.${hosts.hosts.length + 1}',
    protocol: Protocol.ssh,
    sshKeyId: keyId,
  );

  Host host(String label) => hosts.hosts.firstWhere((h) => h.label == label);
  List<String> get labels => [for (final h in hosts.hosts) h.label]..sort();
}

SshKey _key(String id) => SshKey(
  id: id,
  label: 'Work key',
  type: 'ssh-ed25519',
  publicKey: 'ssh-ed25519 AAAA $id',
  fingerprint: 'SHA256:$id',
  created: DateTime.utc(2026, 11, 1),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<_Device>> devices(
    _Cloud cloud,
    List<(String, bool)> which,
  ) async {
    final out = <_Device>[
      for (final (name, secrets) in which)
        _Device(name, cloud, secrets: secrets),
    ];
    addTearDown(() {
      for (final d in out) {
        d.dir.deleteSync(recursive: true);
      }
    });
    for (final d in out) {
      await d.start();
    }
    return out;
  }

  test('a device that syncs without passwords and keys never costs the '
      'others theirs, over many rounds', () async {
    final cloud = _Cloud();
    final [a, b, c] = await devices(cloud, [
      ('Desk', true),
      ('Work laptop', false),
      ('Phone', true),
    ]);
    await a.keys.restore([_key('k1')], {'k1': 'PRIVATE KEY k1'});
    final server = await a.add('Server', keyId: 'k1');
    await a.vault.setPassword(server.id, 'hunter2');
    await a.add('Router');
    await a.vault.setPassword(a.host('Router').id, 'router-pass');
    await a.syncNow();
    await c.syncNow();
    expect(c.keys.keys.map((k) => k.id), ['k1']);
    expect(await c.vault.password(c.host('Server').id), 'hunter2');

    for (var round = 0; round < 6; round++) {
      // The work laptop edits and adds; the others make their own changes.
      await b.syncNow();
      await b.hosts.update(
        b.host('Server').copyWith(username: 'user$round'),
      );
      await b.add('Laptop host $round');
      await b.syncNow();
      await a.syncNow();
      await c.add('Phone host $round');
      await c.syncNow();
      await a.syncNow();
      await b.syncNow();
      for (final d in [a, c]) {
        expect(d.keys.keys.map((k) => k.id), ['k1'], reason: d.name);
        expect(await d.vault.sshKey('k1'), 'PRIVATE KEY k1', reason: d.name);
        expect(d.host('Server').sshKeyId, 'k1', reason: '${d.name} $round');
        expect(d.host('Server').username, 'user$round');
        expect(await d.vault.password(d.host('Server').id), 'hunter2');
        expect(await d.vault.password(d.host('Router').id), 'router-pass');
      }
      // The laptop keeps the link, though it has no key of its own.
      expect(b.host('Server').sshKeyId, 'k1');
      expect(b.keys.keys, isEmpty);
      expect(await b.vault.password(b.host('Server').id), isNull);
    }
    // What the server holds still has them, for a new device.
    final latest = await _codec.decode(cloud.versions.last.$2, _passphrase);
    expect(latest.keys.map((k) => k.id), ['k1']);
    expect(latest.keyPems['k1'], 'PRIVATE KEY k1');
    expect(latest.passwords.values, containsAll(['hunter2', 'router-pass']));
    expect(a.labels, c.labels);
    expect(a.labels, b.labels);

    // A host the laptop deletes takes its password with it, everywhere.
    await b.syncNow();
    await b.hosts.remove(b.host('Router').id);
    await b.syncNow();
    await a.syncNow();
    expect(a.labels, isNot(contains('Router')));
    final after = await _codec.decode(cloud.versions.last.$2, _passphrase);
    expect(after.passwords.values, ['hunter2']);
  });

  test('a server restored from an older backup: devices sync again and '
      'nothing is lost or overwritten', () async {
    final cloud = _Cloud();
    final [a, b] = await devices(cloud, [('Desk', true), ('Phone', true)]);
    await a.add('Old 1');
    await a.add('Old 2');
    await a.syncNow();
    await b.syncNow();
    final backup = cloud.snapshot();
    // After the backup: both add hosts and passwords, and edit one.
    for (var i = 0; i < 3; i++) {
      final h = await a.add('Desk new $i');
      await a.vault.setPassword(h.id, 'pw$i');
      await a.syncNow();
      await b.add('Phone new $i');
      await b.syncNow();
      await a.syncNow();
    }
    await a.hosts.update(a.host('Old 1').copyWith(label: 'Old 1 renamed'));
    await a.syncNow();
    await b.syncNow();
    final want = a.labels;
    expect(b.labels, want);
    final versionBefore = cloud.versions.last.$1;

    // The admin restores the server from the backup.
    cloud.restore(backup);
    expect(cloud.versions.last.$1, lessThan(versionBefore));

    await b.syncNow();
    await a.syncNow();
    await b.syncNow();
    expect(a.labels, want);
    expect(b.labels, want);
    for (var i = 0; i < 3; i++) {
      expect(await a.vault.password(a.host('Desk new $i').id), 'pw$i');
      expect(await b.vault.password(b.host('Desk new $i').id), 'pw$i');
    }
    // The server has it all again, and the versions carry on from there.
    final latest = await _codec.decode(cloud.versions.last.$2, _passphrase);
    expect([for (final h in latest.hosts) h.label]..sort(), want);
    // Both settle: nothing more to push.
    final pushes = cloud.pushes;
    await a.syncNow();
    await b.syncNow();
    expect(cloud.pushes, pushes);
  });

  test('without an epoch, versions that went back are a restore too', () async {
    final cloud = _Cloud();
    final [a, b] = await devices(cloud, [('Desk', true), ('Phone', true)]);
    await a.add('Kept');
    await a.syncNow();
    await b.syncNow();
    final backup = cloud.snapshot();
    await a.add('Added later');
    await a.syncNow();
    await a.add('And another');
    await a.syncNow();
    await b.syncNow();
    final epoch = cloud.epoch;
    cloud.restore(backup);
    cloud.epoch = epoch; // a server that doesn't say
    await b.syncNow();
    await a.syncNow();
    expect(a.labels, ['Added later', 'And another', 'Kept']);
    expect(b.labels, a.labels);
  });

  test('Delete from the Server sticks: the other devices stop, keeping '
      'their connections', () async {
    final cloud = _Cloud();
    final [a, b] = await devices(cloud, [('Desk', true), ('Phone', true)]);
    await a.add('Home');
    await a.syncNow();
    await b.syncNow();
    // As the app's Delete from the Server does.
    final mark = await a.server.syncDelete();
    await a.settings.setSyncAuto(false);
    await a.sync.forgetBase();
    await a.settings.setSyncMark(mark);

    await b.sync.syncNow();
    expect(cloud.versions, isEmpty);
    expect(b.settings.syncAuto, isFalse);
    expect(b.sync.error, isNotNull);
    expect(b.labels, ['Home']);

    // Turned on again here, it starts a new copy (and the other is off).
    await a.settings.setSyncAuto(true);
    await a.syncNow();
    expect(cloud.versions.length, 1);
    // The phone, turned on again too, joins it.
    await b.settings.setSyncAuto(true);
    await b.add('Phone host');
    await b.syncNow();
    await a.syncNow();
    expect(a.labels, ['Home', 'Phone host']);
  });

  test('a push from before the delete is refused, not put back', () async {
    final cloud = _Cloud();
    final [a, b] = await devices(cloud, [('Desk', true), ('Phone', true)]);
    await a.add('Home');
    await a.syncNow();
    await b.syncNow();
    await b.add('Phone host');
    // The delete lands between the phone's look and its push.
    final status = await b.server.syncStatus();
    await a.server.syncDelete();
    await expectLater(
      b.server.syncPush(
        Uint8List.fromList(utf8.encode('x')),
        base: status!.latest!.version,
        device: 'Phone',
        mark: status.mark,
      ),
      throwsA(isA<SyncDeletedElsewhere>()),
    );
    expect(cloud.versions, isEmpty);
  });

  test('Change Sync Passphrase re-seals what is kept and the other devices '
      'are told', () async {
    final cloud = _Cloud();
    final [a, b] = await devices(cloud, [('Desk', true), ('Phone', true)]);
    await a.add('Home');
    await a.syncNow();
    await b.syncNow();
    await a.sync.changePassphrase(_passphrase, 'a brand new passphrase');
    expect(
      await a.vault.secret(syncPassphraseSecret),
      'a brand new passphrase',
    );
    await expectLater(
      _codec.decode(cloud.versions.last.$2, 'a brand new passphrase'),
      completes,
    );
    // This device carries on with it.
    await a.add('Office');
    await a.syncNow();
    // The other is told where and when, and nothing on the server is touched.
    final pushes = cloud.pushes;
    await b.sync.syncNow();
    expect(b.sync.error, contains('Desk'));
    expect(cloud.pushes, pushes);
    await b.vault.setSecret(syncPassphraseSecret, 'a brand new passphrase');
    await b.syncNow();
    expect(b.labels, ['Home', 'Office']);
    // A wrong current one changes nothing.
    await expectLater(
      a.sync.changePassphrase('not it', 'another'),
      throwsA(isA<BackupException>()),
    );
    expect(
      await a.vault.secret(syncPassphraseSecret),
      'a brand new passphrase',
    );
  });

  test('hosts gone from the server all at once are kept, unless they were '
      'deleted on purpose', () async {
    final cloud = _Cloud();
    final [a, b] = await devices(cloud, [('Desk', true), ('Phone', true)]);
    for (final n in ['One', 'Two', 'Three', 'Four']) {
      await a.add(n);
    }
    await a.syncNow();
    await b.syncNow();
    // The phone's host list is lost (not deleted by anyone): it syncs empty.
    await b.hosts.restore(const <Host>[], replace: true);
    await b.syncNow();
    await a.syncNow();
    expect(a.labels, ['Four', 'One', 'Three', 'Two']);
    expect(a.sync.held, hasLength(4));
    // They went back up, so the phone has them again.
    await b.syncNow();
    expect(b.labels, a.labels);

    // Deleted on purpose (three of four): they go everywhere.
    for (final n in ['One', 'Two', 'Three']) {
      await b.hosts.remove(b.host(n).id);
    }
    await b.syncNow();
    await a.syncNow();
    expect(a.labels, ['Four']);
    expect(a.sync.held, isEmpty);
  });
}
