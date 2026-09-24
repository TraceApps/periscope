import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/storage/json_file.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/terminal/known_hosts.dart';

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('periscope_json_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  File file(String name) => File('${tmp.path}/$name');

  test('overlapping writes end with the latest state, never a mix', () async {
    final json = JsonFile(() async => file('x.json'));
    var value = 0;
    final writes = <Future<void>>[
      for (var i = 0; i < 50; i++)
        json.write(() => <String, int>{'v': ++value}),
    ];
    await Future.wait(writes);
    expect(jsonDecode(file('x.json').readAsStringSync()), {'v': value});
    expect(file('x.json.tmp').existsSync(), isFalse);
  });

  test('a rapid run of setting changes leaves a readable file', () async {
    final settings = SettingsStore(directoryOverride: tmp);
    await settings.load();
    await Future.wait(<Future<void>>[
      for (var i = 0; i < 40; i++) settings.setTerminalFontSize(10.0 + i / 4),
    ]);
    final again = SettingsStore(directoryOverride: tmp);
    await again.load();
    expect(again.terminalFontSize, settings.terminalFontSize);
  });

  test('an unreadable hosts file is kept, not overwritten by a save', () async {
    file('hosts.json').writeAsStringSync('[{"id": "a", "label": ');
    final store = HostStore(directoryOverride: tmp);
    await store.load();
    expect(store.loadError, isNotNull);

    await store.add(label: 'New', address: '10.0.0.9', protocol: Protocol.ssh);

    final kept = tmp
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('hosts.json.unreadable-'))
        .toList();
    expect(kept, hasLength(1));
    expect(kept.single.readAsStringSync(), '[{"id": "a", "label": ');
  });

  test('two instances trusting two hosts keep both', () async {
    final a = KnownHosts(directoryOverride: tmp);
    final b = KnownHosts(directoryOverride: tmp);
    await a.load();
    await b.load();

    await a.trust('one:22', 'SHA256:aaa');
    await b.trust('two:22', 'SHA256:bbb');

    final fresh = KnownHosts(directoryOverride: tmp);
    await fresh.load();
    expect(fresh.entries, {'one:22': 'SHA256:aaa', 'two:22': 'SHA256:bbb'});
  });

  test('forgetting elsewhere is seen on the next load', () async {
    final a = KnownHosts(directoryOverride: tmp);
    final b = KnownHosts(directoryOverride: tmp);
    await a.trust('one:22', 'SHA256:aaa');
    await b.load();
    await b.forget('one:22');

    await a.load();
    expect(a.fingerprintFor('one:22'), isNull);
  });
}
