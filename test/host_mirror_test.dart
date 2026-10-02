import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/backup/host_mirror.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/session/keyboard_layouts.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/vault/vault.dart';

/// The server's /api/hosts/mirror, in memory, as gateway.rs does it.
class _Web {
  final Map<String, Map<String, Object?>> hosts = {};

  /// Hosts it refuses to keep, as the real one does for a bad address.
  bool Function(Map<String, Object?>) refuses = (_) => false;

  /// A server from before folders: it keeps and says nothing of them.
  bool noFolders = false;

  /// A server from before sign-in security: it says nothing of it.
  bool noAuth = false;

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
    if (r.url.path == '/api/hosts/mirror' && r.method == 'GET') {
      return http.Response(jsonEncode({'hosts': _out()}), 200);
    }
    if (r.url.path == '/api/hosts/mirror' && r.method == 'PUT') {
      final body = jsonDecode(r.body) as Map;
      for (final h in body['hosts'] as List) {
        final host = (h as Map).cast<String, Object?>();
        if (refuses(host)) continue;
        hosts[host['client_id'] as String] = host;
      }
      for (final id in body['deleted'] as List) {
        hosts.remove(id);
      }
      return http.Response(jsonEncode({'hosts': _out()}), 200);
    }
    return http.Response('{}', 404);
  }

  List<Map<String, Object?>> _out() => [
    for (final h in hosts.values)
      if (noFolders || noAuth)
        {...h}
          ..remove(noFolders ? 'group' : 'auth')
          ..remove(noAuth ? 'auth' : 'group')
      else
        h,
  ];
}

/// The app side of a mirror, over [web].
class _App {
  _App(this.web, this.dir);
  final _Web web;
  final Directory dir;
  late final SettingsStore settings;
  late final PeriscopeServer server;
  late final HostStore hosts;
  late final File base = File('${dir.path}/mirror_base.json');

  Future<void> start() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'app.server.token': 't',
    });
    settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    await settings.setServerAccount(
      url: 'https://s.example.com',
      username: 'jay',
      name: 'Jay',
    );
    server = PeriscopeServer(
      settings: settings,
      vault: Vault(),
      client: MockClient((r) async => web.answer(r)),
    );
    await server.load();
    hosts = HostStore(directoryOverride: dir);
    await hosts.load();
  }

  Future<void> run() =>
      mirrorHosts(server: server, hosts: hosts, baseFile: base);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('hosts go both ways, edits and deletes included', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'app.server.token': 't',
    });
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web();
    final settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    await settings.setServerAccount(
      url: 'https://s.example.com',
      username: 'jay',
      name: 'Jay',
    );
    final server = PeriscopeServer(
      settings: settings,
      vault: Vault(),
      client: MockClient((r) async => web.answer(r)),
    );
    await server.load();
    final hosts = HostStore(directoryOverride: dir);
    await hosts.load();
    final base = File('${dir.path}/mirror_base.json');
    Future<void> run() =>
        mirrorHosts(server: server, hosts: hosts, baseFile: base);
    List<String> labels() => [for (final h in hosts.hosts) h.label]..sort();

    // A host here reaches the web console; a web one reaches here.
    final home = await hosts.add(
      label: 'Home',
      address: '10.0.0.5',
      protocol: Protocol.ssh,
      username: 'jay',
    );
    await hosts.add(
      label: 'Files',
      address: '10.0.0.6',
      protocol: Protocol.sftp,
    );
    web.hosts['w1'] = {
      'client_id': 'w1',
      'label': 'Lab',
      'protocol': 'rdp',
      'address': 'lab.example.com',
      'port': 3389,
      'username': 'admin',
    };
    await run();
    expect(labels(), ['Files', 'Home', 'Lab']);
    expect(web.hosts.keys, containsAll(<String>[home.id, 'w1']));
    // Not a host the web console opens.
    expect(web.hosts.values.any((h) => h['label'] == 'Files'), isFalse);

    // A folder set here reaches the web console, and one set there comes here.
    await hosts.update(
      hosts.hosts.firstWhere((h) => h.id == home.id).copyWith(group: 'Lab'),
    );
    web.hosts['w1'] = {...web.hosts['w1']!, 'group': 'Clients'};
    await run();
    expect(web.hosts[home.id]!['group'], 'Lab');
    expect(hosts.hosts.firstWhere((h) => h.id == 'w1').group, 'Clients');

    // An edit on the web comes here; an edit here goes there.
    web.hosts['w1'] = {...web.hosts['w1']!, 'label': 'Lab 2'};
    await hosts.update(
      hosts.hosts.firstWhere((h) => h.id == home.id).copyWith(label: 'Home 2'),
    );
    await run();
    expect(labels(), ['Files', 'Home 2', 'Lab 2']);
    expect(web.hosts[home.id]!['label'], 'Home 2');

    // A delete on either side holds.
    web.hosts.remove('w1');
    await hosts.remove(home.id);
    await run();
    expect(labels(), ['Files']);
    expect(web.hosts, isEmpty);

    // Nothing changed: nothing is sent.
    var puts = 0;
    final quiet = PeriscopeServer(
      settings: settings,
      vault: Vault(),
      client: MockClient((r) async {
        if (r.method == 'PUT') puts++;
        return web.answer(r);
      }),
    );
    await quiet.load();
    await mirrorHosts(server: quiet, hosts: hosts, baseFile: base);
    expect(puts, 0);
  });

  test(
    'a host the server refuses stays here, and is not read as deleted',
    () async {
      final dir = Directory.systemTemp.createTempSync('periscope-mirror');
      addTearDown(() => dir.deleteSync(recursive: true));
      final web = _Web()..refuses = (h) => '${h['address']}'.contains(' ');
      final app = _App(web, dir);
      await app.start();
      await app.hosts.add(
        label: 'Odd',
        address: 'not a host',
        protocol: Protocol.ssh,
      );
      for (var i = 0; i < 3; i++) {
        await app.run();
      }
      expect(web.hosts, isEmpty);
      expect(app.hosts.hosts.map((h) => h.label), ['Odd']);
    },
  );

  test('a long folder or name is cut to what the server keeps', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web();
    final app = _App(web, dir);
    await app.start();
    final h0 = await app.hosts.add(
      label: 'L' * 70,
      address: '10.0.0.5',
      protocol: Protocol.ssh,
    );
    await app.hosts.update(h0.copyWith(group: 'G' * 70));
    for (var i = 0; i < 3; i++) {
      await app.run();
    }
    final h = h0;
    expect((web.hosts[h.id]!['group'] as String).length, 60);
    expect(app.hosts.hosts.single.label.length, 70);
  });

  test('a server from before folders does not clear them', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web()..noFolders = true;
    final app = _App(web, dir);
    await app.start();
    final h = await app.hosts.add(
      label: 'Home',
      address: '10.0.0.5',
      protocol: Protocol.ssh,
    );
    await app.hosts.update(h.copyWith(group: 'Lab'));
    for (var i = 0; i < 3; i++) {
      await app.run();
    }
    expect(app.hosts.hosts.firstWhere((x) => x.id == h.id).group, 'Lab');
  });

  test(
    'a host kept off the web console is not shown, and leaves when marked',
    () async {
      final dir = Directory.systemTemp.createTempSync('periscope-mirror');
      addTearDown(() => dir.deleteSync(recursive: true));
      final web = _Web();
      final app = _App(web, dir);
      await app.start();
      final shown = await app.hosts.add(
        label: 'Shown',
        address: '10.0.0.5',
        protocol: Protocol.ssh,
      );
      final hidden = await app.hosts.add(
        label: 'Hidden',
        address: '10.0.0.6',
        protocol: Protocol.ssh,
      );
      await app.hosts.update(hidden.copyWith(webPrivate: true));
      await app.run();
      expect(web.hosts.keys, [shown.id]);

      // Marking a shown one takes it off the server and keeps it here.
      await app.hosts.update(shown.copyWith(webPrivate: true));
      await app.run();
      await app.run();
      expect(web.hosts, isEmpty);
      expect(app.hosts.hosts.map((h) => h.label).toSet(), {'Shown', 'Hidden'});
    },
  );

  test('an RDP host\'s sign-in security goes both ways', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web();
    final app = _App(web, dir);
    await app.start();
    final h = await app.hosts.add(
      label: 'Desk',
      address: '10.0.0.5',
      protocol: Protocol.rdp,
    );
    await app.hosts.update(h.copyWith(authMode: AuthMode.tlsOnly));
    await app.run();
    expect(web.hosts[h.id]!['auth'], 'tls');

    // Changed on the web: it reaches the app.
    web.hosts[h.id] = {...web.hosts[h.id]!, 'auth': 'nla'};
    await app.run();
    expect(app.hosts.hosts.single.authMode, AuthMode.nla);
  });

  test('a server from before sign-in security does not reset it', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web()..noAuth = true;
    final app = _App(web, dir);
    await app.start();
    final h = await app.hosts.add(
      label: 'Desk',
      address: '10.0.0.5',
      protocol: Protocol.rdp,
    );
    await app.hosts.update(h.copyWith(authMode: AuthMode.tlsOnly));
    for (var i = 0; i < 3; i++) {
      await app.run();
    }
    expect(app.hosts.hosts.single.authMode, AuthMode.tlsOnly);
  });

  test('display options go both ways, and the web\'s own stay', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web();
    final app = _App(web, dir);
    await app.start();
    final h = await app.hosts.add(
      label: 'Desk',
      address: '10.0.0.5',
      protocol: Protocol.rdp,
    );
    await app.hosts.update(
      h.copyWith(quality: QualityPreset.best, wallpaper: false),
    );
    await app.run();
    expect(web.hosts[h.id]!['options'], {
      'quality': 'best',
      'wallpaper': false,
    });

    // Changed on the web: it reaches the app.
    web.hosts[h.id] = {
      ...web.hosts[h.id]!,
      'options': {
        'quality': 'bandwidth',
        'layout': 0x0407,
        'size': '1920x1080',
      },
    };
    await app.run();
    final mine = app.hosts.hosts.single;
    expect(mine.quality, QualityPreset.bandwidth);
    expect(mine.keyboardLayout, RemoteLayout.german);
    expect(mine.resolution?.width, 1920);
    expect(mine.wallpaper, isNull);
  });
}
