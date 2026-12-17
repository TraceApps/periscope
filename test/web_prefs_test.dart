import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/backup/web_prefs.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/router_networks.dart';

/// The server's /api/me/prefs, newest choice winning, as prefs.rs keeps it.
class _Web {
  final Map<String, Map<String, Object?>> prefs = {};
  int puts = 0;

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
    if (r.url.path == '/api/me/prefs' && r.method == 'PUT') {
      puts++;
      final sent = (jsonDecode(r.body) as Map)['prefs'] as Map;
      for (final e in sent.entries) {
        final at = (e.value as Map)['at'] as int;
        if (at > ((prefs[e.key]?['at'] as int?) ?? 0)) {
          prefs[e.key as String] = (e.value as Map).cast<String, Object?>();
        }
      }
    }
    if (r.url.path == '/api/me/prefs') {
      return http.Response(jsonEncode({'prefs': prefs}), 200);
    }
    return http.Response('{}', 404);
  }
}

/// Signed in to a server whose prefs are [web]'s, with settings kept in a
/// new folder (holding [file] as its settings, when given). Returns the
/// settings and a mirror pass.
Future<(SettingsStore, Future<void> Function())> _signedIn(
  _Web web, {
  String? file,
}) async {
  FlutterSecureStorage.setMockInitialValues(<String, String>{
    'app.server.token': 't',
  });
  final dir = Directory.systemTemp.createTempSync('periscope-prefs');
  addTearDown(() => dir.deleteSync(recursive: true));
  if (file != null) File('${dir.path}/settings.json').writeAsStringSync(file);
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
  return (settings, () => mirrorPrefs(server: server, settings: settings));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the Wake routers are one list with the web console', () async {
    final web = _Web();
    final (settings, run) = await _signedIn(web);

    // Set up here: goes up as the server keeps it.
    await settings.setWakeRouters(<WakeRouterEntry>[
      WakeRouterEntry(
        'b6c1-router',
        networks: <Ipv4Net>[Ipv4Net.tryParse('192.168.1.0/24')!],
      ),
      const WakeRouterEntry('office', manual: true),
    ]);
    await run();
    expect(web.prefs['wake_routers']!['v'], <Object?>[
      <String, Object?>{
        'id': 'b6c1-router',
        'networks': <String>['192.168.1.0/24'],
      },
      <String, Object?>{'id': 'office', 'networks': <String>[], 'manual': true},
    ]);
    final puts = web.puts;
    await run();
    expect(web.puts, puts);

    // The same list back from the server (its keys in its own order), newer:
    // nothing changes here.
    var changes = 0;
    settings.addListener(() => changes++);
    final later = DateTime.now().millisecondsSinceEpoch + 5000;
    web.prefs['wake_routers'] = <String, Object?>{
      'v': <Object?>[
        <String, Object?>{
          'networks': <String>['192.168.1.0/24'],
          'id': 'b6c1-router',
        },
        <String, Object?>{'manual': true, 'id': 'office', 'networks': []},
      ],
      'at': later,
    };
    await run();
    expect(changes, 0);
    expect(web.puts, puts);

    // Changed on the web (or networks the server read from a router): taken.
    web.prefs['wake_routers'] = <String, Object?>{
      'v': <Object?>[
        <String, Object?>{
          'id': 'office',
          'networks': <String>['172.17.0.0/16'],
        },
      ],
      'at': later + 10,
    };
    await run();
    expect(changes, 1);
    expect(settings.wakeRouters.map((r) => r.id), <String>['office']);
    expect('${settings.wakeRouters.single.networks.single}', '172.17.0.0/16');
    expect(settings.wakeRouters.single.manual, isFalse);
  });

  test('the single router of earlier versions reaches the server', () async {
    final web = _Web();
    final (settings, run) = await _signedIn(
      web,
      file: '{"wakeRouterId":"r1","_changed":{"wakeRouterId":1700000000000}}',
    );
    expect(settings.wakeRouters.map((r) => r.id), <String>['r1']);
    await run();
    expect(web.prefs['wake_routers'], <String, Object?>{
      'v': <Object?>[
        <String, Object?>{'id': 'r1', 'networks': <String>[]},
      ],
      'at': 1700000000000,
    });
    // Still not in a backup.
    expect(settings.exportable().containsKey('wakeRouters'), isFalse);
  });

  test('routers and looks chosen before choices had times still go up', () async {
    // As kept by an app from before it synced its settings: no times at all.
    final web = _Web();
    final (settings, run) = await _signedIn(
      web,
      file:
          '{"wakeRouters":[{"id":"asus","networks":["192.168.41.0/24"]}],"themeMode":"dark"}',
    );
    await run();
    expect(web.prefs['wake_routers'], <String, Object?>{
      'v': <Object?>[
        <String, Object?>{
          'id': 'asus',
          'networks': <String>['192.168.41.0/24'],
        },
      ],
      'at': 1,
    });
    expect(web.prefs['theme']?['v'], 'dark');
    // A choice made anywhere since wins over it.
    web.prefs['theme'] = <String, Object?>{'v': 'light', 'at': 5};
    await run();
    expect(settings.themeMode, ThemeMode.light);
  });

  test('the look goes both ways, the newest choice winning', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'app.server.token': 't',
    });
    final dir = Directory.systemTemp.createTempSync('periscope-prefs');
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
    Future<void> run() => mirrorPrefs(server: server, settings: settings);

    // Chosen here: goes up, in the form the web console keeps.
    await settings.setThemeMode(ThemeMode.dark);
    await settings.setAccent(const Color(0xFFFF6B8B));
    await settings.setAmoled(true);
    await run();
    expect(web.prefs['theme']!['v'], 'dark');
    expect(web.prefs['accent']!['v'], '#ff6b8b');
    expect(web.prefs['black']!['v'], true);
    expect(web.prefs.containsKey('calm'), isFalse);

    // Nothing new: nothing sent again.
    final puts = web.puts;
    await run();
    expect(web.puts, puts);

    // Chosen later on the web: it comes in, the accent as an opaque color.
    final later = DateTime.now().millisecondsSinceEpoch + 5000;
    web.prefs['theme'] = {'v': 'light', 'at': later};
    web.prefs['accent'] = {'v': '#3b9bff', 'at': later};
    web.prefs['calm'] = {'v': true, 'at': later};
    web.prefs['terminal_theme'] = {'v': 'nord', 'at': later};
    await run();
    expect(settings.themeMode, ThemeMode.light);
    expect(settings.accent, const Color(0xFF3B9BFF));
    expect(settings.reduceMotion, isTrue);
    expect(settings.terminalTheme, TerminalTheme.nord);
    expect(settings.amoled, isTrue);

    // The web's default accent clears it here.
    web.prefs['accent'] = {'v': '', 'at': later + 10};
    await run();
    expect(settings.accent, isNull);

    // An older choice on the web doesn't undo a newer one made here.
    await settings.setThemeMode(ThemeMode.dark);
    web.prefs['theme'] = {
      'v': 'system',
      'at': DateTime.now().millisecondsSinceEpoch - 60000,
    };
    await run();
    expect(settings.themeMode, ThemeMode.dark);
    expect(web.prefs['theme']!['v'], 'dark');
  });
}
