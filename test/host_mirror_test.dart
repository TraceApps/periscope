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
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/vault/vault.dart';

/// The server's /api/hosts/mirror, in memory, as gateway.rs does it.
class _Web {
  final Map<String, Map<String, Object?>> hosts = {};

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
      return http.Response(jsonEncode({'hosts': hosts.values.toList()}), 200);
    }
    if (r.url.path == '/api/hosts/mirror' && r.method == 'PUT') {
      final body = jsonDecode(r.body) as Map;
      for (final h in body['hosts'] as List) {
        hosts[(h as Map)['client_id'] as String] = h.cast<String, Object?>();
      }
      for (final id in body['deleted'] as List) {
        hosts.remove(id);
      }
      return http.Response(jsonEncode({'hosts': hosts.values.toList()}), 200);
    }
    return http.Response('{}', 404);
  }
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
}
