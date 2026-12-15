import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/backup/host_mirror.dart';
import 'package:periscope/features/backup/mirror_merge.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/model/host_os.dart';
import 'package:periscope/features/session/keyboard_layouts.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/terminal/known_hosts.dart';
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

  /// Runs once as an app's PUT arrives, before it is applied: an edit made
  /// on the web in between the app reading and sending.
  void Function()? beforePut;

  /// The server's data epoch (a restore from a backup makes a new one);
  /// null for a server from before it.
  String? epoch;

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
      return http.Response(
        jsonEncode({'hosts': _out(), 'epoch': ?epoch}),
        200,
      );
    }
    if (r.url.path == '/api/hosts/mirror' && r.method == 'PUT') {
      final body = jsonDecode(r.body) as Map;
      beforePut?.call();
      beforePut = null;
      for (final h in body['hosts'] as List) {
        final host = (h as Map).cast<String, Object?>();
        if (refuses(host)) continue;
        final held = hosts[host['client_id'] as String];
        // As the server does: a host changed since the app saw it is kept.
        if (held != null &&
            host['expected'] != null &&
            held['modified'] != host['expected']) {
          continue;
        }
        hosts[host['client_id'] as String] = {...host}..remove('expected');
      }
      for (final id in body['deleted'] as List) {
        hosts.remove(id);
      }
      return http.Response(
        jsonEncode({'hosts': _out(), 'epoch': ?epoch}),
        200,
      );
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

  /// Which server this is, as the app keys what it last agreed on.
  String? serverKey;
  late final MirrorLog log = MirrorLog(File('${dir.path}/mirror_log.json'));
  late final KnownHosts known = KnownHosts(directoryOverride: dir);
  late final KnownHosts certs = KnownHosts.certificates(directoryOverride: dir);

  Future<void> run() => mirrorHosts(
    server: server,
    hosts: hosts,
    baseFile: base,
    log: log,
    knownHosts: known,
    knownCertificates: certs,
  );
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
      address: '198.51.100.5',
      protocol: Protocol.ssh,
      username: 'jay',
    );
    await hosts.add(
      label: 'Files',
      address: '198.51.100.6',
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
      address: '198.51.100.5',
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
      address: '198.51.100.5',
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
        address: '198.51.100.5',
        protocol: Protocol.ssh,
      );
      final hidden = await app.hosts.add(
        label: 'Hidden',
        address: '198.51.100.6',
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
      address: '198.51.100.5',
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
      address: '198.51.100.5',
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
      address: '198.51.100.5',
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

  test('wake address, star, notes, tags, how it connects and the system '
      'go both ways', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web();
    final app = _App(web, dir);
    await app.start();
    final h = await app.hosts.add(
      label: 'Desk',
      address: '198.51.100.5',
      protocol: Protocol.rdp,
      macAddress: 'AA-BB-CC-DD-EE-FF',
    );
    await app.hosts.update(
      h.copyWith(
        favorite: true,
        notes: 'Living room PC\nBIOS is F2',
        tags: const ['lab', 'tv'],
        gateway: 'gw.example.com:443',
        gatewayUsername: 'jay',
        playAudio: false,
        shareFolder: false,
        microphone: true,
        viewOnly: true,
        wakeViaId: 'router-1',
        os: HostOs(
          id: 'windows',
          name: 'Windows 11',
          source: OsSource.ssh,
          checked: DateTime(2026, 10, 2),
        ),
      ),
    );
    await app.run();
    expect(web.hosts[h.id]!['rev'], 3);
    expect(web.hosts[h.id]!['options'], {
      'gateway': 'gw.example.com:443',
      'gateway_user': 'jay',
      'sound': false,
      'drive': false,
      'microphone': true,
      'view_only': true,
      'mac': 'aa:bb:cc:dd:ee:ff',
      'wake_via': 'router-1',
      'favorite': true,
      'notes': 'Living room PC\nBIOS is F2',
      'tags': ['lab', 'tv'],
      'os': {'id': 'windows', 'name': 'Windows 11'},
    });

    // Changed on the web: the wake address, the star, notes and tags come
    // in, and the system this device found stays.
    web.hosts[h.id] = {
      ...web.hosts[h.id]!,
      'options': {
        'mac': '11:22:33:44:55:66',
        'wake_via': 'router-2',
        'notes': 'Moved to the office',
        'tags': ['office'],
      },
    };
    await app.run();
    final mine = app.hosts.hosts.single;
    expect(mine.macAddress, '11:22:33:44:55:66');
    expect(mine.wakeViaId, 'router-2');
    expect(mine.favorite, isFalse);
    expect(mine.notes, 'Moved to the office');
    expect(mine.tags, ['office']);
    expect(mine.gateway, isNull);
    expect(mine.playAudio, isNull);
    expect(mine.microphone, isNull);
    expect(mine.viewOnly, isFalse);
    expect(mine.os?.name, 'Windows 11');

    // A host made on the web arrives with its wake address, star and system.
    web.hosts['made-on-web'] = {
      'client_id': 'made-on-web',
      'label': 'Nas',
      'protocol': 'ssh',
      'address': '198.51.100.9',
      'port': 22,
      'username': 'root',
      'group': '',
      'auth': 'auto',
      'options': {
        'mac': 'de:ad:be:ef:00:01',
        'favorite': true,
        'tags': ['storage'],
        'os': {'id': 'unraid', 'name': 'Unraid'},
      },
    };
    await app.run();
    final nas = app.hosts.hosts.firstWhere((x) => x.id == 'made-on-web');
    expect(nas.macAddress, 'de:ad:be:ef:00:01');
    expect(nas.favorite, isTrue);
    expect(nas.tags, ['storage']);
    expect(nas.os?.id, 'unraid');
    // Nothing differs now, so nothing is sent again.
    final before = jsonEncode(web.hosts['made-on-web']);
    await app.run();
    expect(jsonEncode(web.hosts['made-on-web']), before);
  });

  test('an unknown system never makes two copies conflict', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web();
    final app = _App(web, dir);
    await app.start();
    final h = await app.hosts.add(
      label: 'Box',
      address: '198.51.100.7',
      protocol: Protocol.ssh,
    );
    await app.run();
    // This device finds the system out after the hosts were matched.
    await app.hosts.update(
      h.copyWith(
        os: HostOs(
          id: 'arch',
          name: 'Arch Linux',
          source: OsSource.ssh,
          checked: DateTime(2026, 10, 2),
        ),
      ),
    );
    await app.run();
    expect(web.hosts[h.id]!['options'], {
      'os': {'id': 'arch', 'name': 'Arch Linux'},
    });
  });

  int secs(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  test('a name changed here and notes changed on the web both stay', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web();
    final app = _App(web, dir);
    await app.start();
    final h = await app.hosts.add(
      label: 'Desk',
      address: '198.51.100.5',
      protocol: Protocol.rdp,
    );
    await app.run();
    expect(web.hosts[h.id]!['label'], 'Desk');

    // Both sides edit different things before the next sync.
    await app.hosts.update(app.hosts.hosts.single.copyWith(label: 'Phone'));
    web.hosts[h.id] = {
      ...web.hosts[h.id]!,
      'options': {'notes': 'from the web'},
      'modified': secs(DateTime.now()) + 5,
    };
    await app.run();
    final mine = app.hosts.hosts.single;
    expect(mine.label, 'Phone');
    expect(mine.notes, 'from the web');
    expect(web.hosts[h.id]!['label'], 'Phone');
    expect((web.hosts[h.id]!['options'] as Map)['notes'], 'from the web');
    final kinds = [for (final n in app.log.read()) n.kind];
    expect(kinds, containsAll(['in', 'out']));
    expect(kinds, isNot(contains('clash')));
  });

  test('the same field changed on both: newest wins, it is logged, and the '
      'loser can come back', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web();
    final app = _App(web, dir);
    await app.start();
    final h = await app.hosts.add(
      label: 'Desk',
      address: '198.51.100.5',
      protocol: Protocol.rdp,
    );
    await app.run();

    // The web edit is newer than the one here.
    await app.hosts.update(app.hosts.hosts.single.copyWith(label: 'Phone'));
    web.hosts[h.id] = {
      ...web.hosts[h.id]!,
      'label': 'Web',
      'modified': secs(DateTime.now()) + 60,
    };
    await app.run();
    expect(app.hosts.hosts.single.label, 'Web');
    final clash = app.log.read().singleWhere((n) => n.kind == 'clash');
    expect((clash.field, clash.kept), ('label', Side.web));
    expect((clash.keptValue, clash.otherValue), ('Web', 'Phone'));
    expect(clash.byTime, isTrue);

    // Turning it around: this device's value is edited back in, newest now.
    await app.hosts.update(
      hostWith(
        app.hosts.hosts.single,
        withField(
          MirrorHost.of(app.hosts.hosts.single),
          'label',
          clash.otherValue,
        ),
      ),
    );
    await app.run();
    expect(app.hosts.hosts.single.label, 'Phone');
    expect(web.hosts[h.id]!['label'], 'Phone');
  });

  test(
    'a host the web changed while the app was sending is not overwritten',
    () async {
      final dir = Directory.systemTemp.createTempSync('periscope-mirror');
      addTearDown(() => dir.deleteSync(recursive: true));
      final web = _Web();
      final app = _App(web, dir);
      await app.start();
      final h = await app.hosts.add(
        label: 'Desk',
        address: '198.51.100.5',
        protocol: Protocol.rdp,
      );
      await app.run();
      await app.hosts.update(app.hosts.hosts.single.copyWith(label: 'Phone'));
      web.beforePut = () {
        web.hosts[h.id] = {
          ...web.hosts[h.id]!,
          'options': {'notes': 'changed meanwhile'},
          'modified': secs(DateTime.now()) + 5,
        };
      };
      await app.run();
      // The web's edit stands, and nothing was claimed as sent.
      expect(web.hosts[h.id]!['label'], 'Desk');
      expect(
        (web.hosts[h.id]!['options'] as Map)['notes'],
        'changed meanwhile',
      );
      expect(app.log.read().where((n) => n.kind == 'out'), isEmpty);
      // The next run merges the two: both edits end up on both sides.
      await app.run();
      expect(app.hosts.hosts.single.label, 'Phone');
      expect(app.hosts.hosts.single.notes, 'changed meanwhile');
      expect(web.hosts[h.id]!['label'], 'Phone');
      expect(
        (web.hosts[h.id]!['options'] as Map)['notes'],
        'changed meanwhile',
      );
    },
  );

  test(
    'a key trusted on one side is trusted on the other, never replaced',
    () async {
      final dir = Directory.systemTemp.createTempSync('periscope-mirror');
      addTearDown(() => dir.deleteSync(recursive: true));
      final web = _Web();
      final app = _App(web, dir);
      await app.start();
      final ssh = await app.hosts.add(
        label: 'Box',
        address: '198.51.100.7',
        protocol: Protocol.ssh,
      );
      final rdp = await app.hosts.add(
        label: 'Desk',
        address: '198.51.100.5',
        protocol: Protocol.rdp,
      );
      // Trusted here: goes to the web console, SSH keys and certificates apart.
      await app.known.trust('198.51.100.7:22', 'SHA256:keyFromHere');
      await app.certs.trust('198.51.100.5:3389', 'cafe01');
      await app.run();
      expect(web.hosts[ssh.id]!['trust'], 'SHA256:keyFromHere');
      expect(web.hosts[rdp.id]!['trust'], 'cafe01');
      expect(app.log.read().where((n) => n.kind == 'trusted_out').length, 2);

      // Trusted on the web only: it comes in.
      web.hosts['w1'] = {
        'client_id': 'w1',
        'label': 'Nas',
        'protocol': 'ssh',
        'address': '198.51.100.9',
        'port': 22,
        'username': '',
        'group': '',
        'auth': 'auto',
        'options': <String, Object?>{},
        'modified': 1,
        'trust': 'SHA256:keyFromWeb',
      };
      await app.run();
      await app.known.load();
      expect(app.known.fingerprintFor('198.51.100.9:22'), 'SHA256:keyFromWeb');
      expect(app.log.read().any((n) => n.kind == 'trusted_in'), isTrue);

      // Different keys: neither is replaced, and it's said once.
      web.hosts[ssh.id] = {...web.hosts[ssh.id]!, 'trust': 'SHA256:otherKey'};
      await app.run();
      await app.run();
      await app.known.load();
      expect(app.known.fingerprintFor('198.51.100.7:22'), 'SHA256:keyFromHere');
      expect(web.hosts[ssh.id]!['trust'], 'SHA256:otherKey');
      expect(app.log.read().where((n) => n.kind == 'trust_differs').length, 1);
    },
  );

  test('a server restored from an older backup: hosts added since stay, '
      'here and there', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web()..epoch = 'e1';
    final app = _App(web, dir);
    await app.start();
    for (var i = 0; i < 8; i++) {
      await app.hosts.add(
        label: 'Old $i',
        address: '192.0.2.${i + 1}',
        protocol: Protocol.ssh,
      );
    }
    await app.run();
    final backup = {
      for (final e in web.hosts.entries) e.key: {...e.value},
    };
    final added = await app.hosts.add(
      label: 'Added since',
      address: '192.0.2.50',
      protocol: Protocol.ssh,
    );
    await app.run();
    expect(web.hosts.keys, contains(added.id));
    // The admin restores the server from the backup: a new epoch, and the
    // host added since gone from it (too few for the all-at-once guard).
    web.hosts
      ..clear()
      ..addAll(backup);
    web.epoch = 'e2';
    await app.run();
    expect(app.hosts.hosts.map((h) => h.label), contains('Added since'));
    expect(web.hosts.keys, contains(added.id));
    // From then on, a delete on the web is a delete again.
    web.hosts.remove(added.id);
    await app.run();
    expect(app.hosts.hosts.map((h) => h.label), isNot(contains('Added since')));
  });

  test('a bulk delete on the web console sticks when the server says its epoch',
      () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web()..epoch = 'e1';
    final app = _App(web, dir);
    await app.start();
    for (var i = 0; i < 6; i++) {
      await app.hosts.add(
        label: 'Host $i',
        address: '192.0.2.${i + 1}',
        protocol: Protocol.ssh,
      );
    }
    await app.run();
    // Five of six deleted on the web console, on purpose.
    final keep = app.hosts.hosts.first.id;
    web.hosts.removeWhere((id, _) => id != keep);
    await app.run();
    expect(app.hosts.hosts.map((h) => h.id), [keep]);
    expect(web.hosts.keys, [keep]);
  });

  test('another server never reads as every host deleted', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web();
    final app = _App(web, dir)..serverKey = 'https://one.example.com';
    await app.start();
    final a = await app.hosts.add(
      label: 'A',
      address: '198.51.100.1',
      protocol: Protocol.ssh,
    );
    final b = await app.hosts.add(
      label: 'B',
      address: '198.51.100.2',
      protocol: Protocol.ssh,
    );
    await app.run();
    expect(web.hosts.keys, containsAll([a.id, b.id]));
    // Signed in to a different server, which has none of them: they stay here and
    // go up to it, instead of being deleted as if it had removed them.
    web.hosts.clear();
    app.serverKey = 'https://two.example.com';
    await app.run();
    expect(app.hosts.hosts.map((h) => h.label).toSet(), {'A', 'B'});
    expect(web.hosts.keys, containsAll([a.id, b.id]));
  });

  test(
    'a server reset that empties the list does not empty this device',
    () async {
      final dir = Directory.systemTemp.createTempSync('periscope-mirror');
      addTearDown(() => dir.deleteSync(recursive: true));
      final web = _Web();
      final app = _App(web, dir);
      await app.start();
      for (final n in ['A', 'B', 'C']) {
        await app.hosts.add(
          label: n,
          address: '198.51.100.${n.codeUnitAt(0)}',
          protocol: Protocol.ssh,
        );
      }
      await app.run();
      // The server is restored from an older backup: the same server, none of them.
      web.hosts.clear();
      await app.run();
      expect(app.hosts.hosts.length, 3);
      expect(web.hosts.length, 3, reason: 'sent back up');
      expect(app.log.read().any((n) => n.kind == 'blocked'), isTrue);
      // One real deletion on the web still goes through.
      web.hosts.remove(app.hosts.hosts.first.id);
      await app.run();
      expect(app.hosts.hosts.length, 2);
    },
  );

  test('notes longer than the server keeps stay whole here', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web();
    final app = _App(web, dir);
    await app.start();
    final h = await app.hosts.add(
      label: 'Box',
      address: '198.51.100.7',
      protocol: Protocol.ssh,
    );
    final long = 'n' * 1500;
    await app.hosts.update(
      app.hosts.hosts.single.copyWith(notes: long, label: 'Box '),
    );
    await app.run();
    expect(
      ((web.hosts[h.id]!['options'] as Map)['notes'] as String).length,
      1000,
    );
    expect(
      web.hosts[h.id]!['label'],
      'Box',
      reason: 'trimmed as the server keeps it',
    );
    // The web renames it: the device's own notes are not cut to match.
    web.hosts[h.id] = {
      ...web.hosts[h.id]!,
      'label': 'Renamed',
      'modified': secs(DateTime.now()) + 9,
    };
    await app.run();
    expect(app.hosts.hosts.single.label, 'Renamed');
    expect(app.hosts.hosts.single.notes, long);
    // And a trailing space doesn't make it send again every time.
    final before = jsonEncode(web.hosts[h.id]);
    await app.run();
    expect(jsonEncode(web.hosts[h.id]), before);
  });

  test('wrong-typed values from the server are left out, not fatal', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final web = _Web();
    final app = _App(web, dir);
    await app.start();
    web.hosts['w1'] = {
      'client_id': 'w1',
      'label': 'Odd',
      'protocol': 'rdp',
      'address': '198.51.100.9',
      'port': '3389',
      'username': '',
      'group': '',
      'auth': 'auto',
      'modified': 'yesterday',
      'options': <String, Object?>{
        'sound': 'yes',
        'tags': 5,
        'drive': false,
        'notes': 7,
      },
    };
    web.hosts['w2'] = {
      'client_id': 'w2',
      'label': 'Fine',
      'protocol': 'ssh',
      'address': '198.51.100.10',
      'port': 22,
      'username': '',
      'group': '',
      'auth': 'auto',
      'options': <String, Object?>{},
    };
    await app.run();
    final labels = {for (final h in app.hosts.hosts) h.label: h};
    expect(labels.keys, containsAll(['Odd', 'Fine']));
    expect(labels['Odd']!.playAudio, isNull);
    expect(labels['Odd']!.shareFolder, isFalse);
    expect(labels['Odd']!.port, 3389);
  });

  test('only what a person chooses stamps a host as edited', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-mirror');
    addTearDown(() => dir.deleteSync(recursive: true));
    final app = _App(_Web(), dir);
    await app.start();
    final h = await app.hosts.add(
      label: 'Box',
      address: '198.51.100.7',
      protocol: Protocol.ssh,
    );
    final stamped = app.hosts.hosts.single.modified;
    expect(stamped, isNotNull);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    // The app learning the MAC, finding the system, adding a tunnel's key: not edits.
    await app.hosts.update(
      app.hosts.hosts.single.copyWith(
        macAddress: 'aa:bb:cc:dd:ee:ff',
        sshKeyId: 'k1',
      ),
    );
    expect(app.hosts.hosts.single.modified, stamped);
    // The person renaming it is.
    await app.hosts.update(app.hosts.hosts.single.copyWith(label: 'Renamed'));
    expect(app.hosts.hosts.single.modified!.isAfter(stamped!), isTrue);
    expect(h.id, app.hosts.hosts.single.id);
  });
}
