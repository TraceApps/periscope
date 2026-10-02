import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart' show ThemeMode;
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

/// The server's side of /api/me/sync, in memory, as sync.rs does it.
class _Cloud {
  final List<(int, Uint8List, String)> versions = [];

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
      return http.Response(jsonEncode(_status()), 200);
    }
    if (r.url.path == '/api/me/sync' && r.method == 'PUT') {
      final base = int.parse(r.url.queryParameters['base'] ?? '0');
      final latest = versions.isEmpty ? 0 : versions.last.$1;
      if (base != latest) return http.Response(jsonEncode(_status()), 409);
      versions.add((
        latest + 1,
        r.bodyBytes,
        r.url.queryParameters['device'] ?? '',
      ));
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

  Map<String, Object?> _status() => {
    'max_bytes': 8000000,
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
}

class _Device {
  _Device(this.name, _Cloud cloud)
    : dir = Directory.systemTemp.createTempSync('periscope-dev-$name'),
      vault = Vault() {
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
  final Directory dir;
  final Vault vault;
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
    await settings.setSyncSecrets(false);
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

  Future<Host> add(String label) =>
      hosts.add(label: label, address: '10.0.0.1', protocol: Protocol.rdp);
  List<String> get labels => [for (final h in hosts.hosts) h.label]..sort();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'two devices converge: adds, edits and deletes travel both ways',
    () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'app.server.token': 'tok',
        'app.$syncPassphraseSecret': 'a sync passphrase',
      });
      final cloud = _Cloud();
      final a = _Device('Pixel', cloud);
      final b = _Device('Laptop', cloud);
      addTearDown(() {
        a.dir.deleteSync(recursive: true);
        b.dir.deleteSync(recursive: true);
      });
      await a.start();
      await b.start();

      final home = await a.add('Home');
      await a.add('Office');
      await a.sync.syncNow();
      expect(a.sync.error, isNull);
      expect(cloud.versions.length, 1);

      // A new device brings in what's there, and adds its own.
      await b.sync.syncNow();
      expect(b.sync.error, isNull);
      expect(b.labels, ['Home', 'Office']);
      await b.add('Lab');
      await b.sync.syncNow();
      expect(cloud.versions.length, 2);

      // The first picks it up; it renames one and deletes another.
      await a.sync.syncNow();
      expect(a.labels, ['Home', 'Lab', 'Office']);
      await a.hosts.update(
        a.hosts.hosts
            .firstWhere((h) => h.id == home.id)
            .copyWith(label: 'Home 2'),
      );
      await a.hosts.remove(
        a.hosts.hosts.firstWhere((h) => h.label == 'Office').id,
      );
      await a.sync.syncNow();

      await b.sync.syncNow();
      expect(b.labels, ['Home 2', 'Lab']);
      // Nothing changed: nothing is pushed.
      final before = cloud.versions.length;
      await b.sync.syncNow();
      await a.sync.syncNow();
      expect(cloud.versions.length, before);
    },
  );

  Future<(_Device, _Device)> disagree() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'app.server.token': 'tok',
      'app.$syncPassphraseSecret': 'a sync passphrase',
    });
    final cloud = _Cloud();
    final a = _Device('Pixel', cloud);
    final b = _Device('Laptop', cloud);
    addTearDown(() {
      a.dir.deleteSync(recursive: true);
      b.dir.deleteSync(recursive: true);
    });
    await a.start();
    await b.start();
    await a.add('Shared');
    await a.sync.syncNow();
    await b.sync.syncNow();
    await a.hosts.update(a.hosts.hosts.single.copyWith(label: 'From A'));
    await b.hosts.update(b.hosts.hosts.single.copyWith(label: 'From B'));
    await a.sync.syncNow();
    await b.sync.syncNow();
    return (a, b);
  }

  test('both edit the same host: the server\'s stays and you choose', () async {
    final (a, b) = await disagree();
    expect(b.labels, ['From A']);
    expect(b.sync.conflicts.length, 1);
    expect(b.sync.conflicts.single.local.label, 'From B');

    await b.sync.resolve(b.sync.conflicts.single, keepMine: true);
    expect(b.sync.conflicts, isEmpty);
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.labels, ['From B']);
    expect(b.labels, ['From B']);
  });

  test('keeping both leaves a copy on each device', () async {
    final (a, b) = await disagree();
    await b.sync.resolve(b.sync.conflicts.single, keepBoth: true);
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.labels, b.labels);
    expect(a.labels, ['From A', 'From B (this device)']);
  });

  test('taking the server\'s just clears the question', () async {
    final (_, b) = await disagree();
    await b.sync.resolve(b.sync.conflicts.single);
    expect(b.sync.conflicts, isEmpty);
    expect(b.labels, ['From A']);
  });

  test('settings follow you, the newest choice winning', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'app.server.token': 'tok',
      'app.$syncPassphraseSecret': 'a sync passphrase',
    });
    final cloud = _Cloud();
    final a = _Device('Pixel', cloud);
    final b = _Device('Laptop', cloud);
    addTearDown(() {
      a.dir.deleteSync(recursive: true);
      b.dir.deleteSync(recursive: true);
    });
    await a.start();
    await b.start();
    await a.add('Home');
    await a.settings.setThemeMode(ThemeMode.dark);
    await a.settings.setTextScale(1.4); // depends on the screen: stays here
    await a.sync.syncNow();
    await b.sync.syncNow();
    expect(b.settings.themeMode, ThemeMode.dark);
    expect(b.settings.textScale, isNot(1.4));

    // B changes its mind later; A follows.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await b.settings.setThemeMode(ThemeMode.light);
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.settings.themeMode, ThemeMode.light);

    // Switched off, a device keeps its own.
    await a.settings.setSyncAppSettings(false);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await b.settings.setThemeMode(ThemeMode.dark);
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.settings.themeMode, ThemeMode.light);
  });

  test('without the passphrase it says so and sends nothing', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'app.server.token': 'tok',
    });
    final cloud = _Cloud();
    final a = _Device('Pixel', cloud);
    addTearDown(() => a.dir.deleteSync(recursive: true));
    await a.start();
    await a.add('Home');
    await a.sync.syncNow();
    expect(a.sync.error, isNotNull);
    expect(cloud.versions, isEmpty);
  });
}
