import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/shortcuts/launcher_shortcuts.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late HostStore hosts;
  late SettingsStore settings;
  late LauncherShortcuts shortcuts;
  final l = lookupAppLocalizations(const Locale('en'));

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('periscope_shortcuts_');
    hosts = HostStore(directoryOverride: dir);
    settings = SettingsStore(directoryOverride: dir);
    await hosts.load();
    await settings.load();
    shortcuts = LauncherShortcuts(
      hosts: hosts,
      settings: settings,
      channel: const MethodChannel('test/shortcuts'),
      enabled: false,
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Host> add(String label, {String? mac, Protocol p = Protocol.rdp}) =>
      hosts.add(
        label: label,
        address: '10.0.0.1',
        protocol: p,
        macAddress: mac,
      );

  test('most recent first, three to connect and one to wake', () async {
    final a = await add('A');
    final b = await add('B', mac: '00:00:5e:00:53:11');
    final c = await add('C', p: Protocol.ssh);
    await add('D');
    await add('E');
    await hosts.markConnected(a.id);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await hosts.markConnected(c.id);

    final items = shortcuts.shortcuts(l);
    expect(items, hasLength(4));
    expect(items[0]['host'], c.id, reason: 'most recent');
    expect(items[0]['terminal'], isTrue);
    expect(items[1]['host'], a.id);
    expect(items.last['action'], 'wake');
    expect(items.last['host'], b.id);
    expect(items.last['label'], 'Wake B');
  });

  test('with nothing to wake, four hosts to connect', () async {
    for (final n in <String>['A', 'B', 'C', 'D', 'E']) {
      await add(n);
    }
    final items = shortcuts.shortcuts(l);
    expect(items, hasLength(4));
    expect(items.every((i) => i['action'] == 'connect'), isTrue);
  });

  test('the tile names its host, and forgets one that cannot wake', () async {
    final b = await add('Desk', mac: '00:00:5e:00:53:11');
    expect(shortcuts.tile(l), isNull, reason: 'none chosen');
    await settings.setTileHostId(b.id);
    final tile = shortcuts.tile(l)!;
    expect(tile['label'], 'Wake Desk');
    expect(tile['mac'], '00:00:5e:00:53:11');
    expect(tile['relay'], isFalse);
    await hosts.update(b.copyWith(clearMac: true));
    expect(shortcuts.tile(l), isNull);
  });

  test(
    'the widget lists favorites first, then recent, with its words',
    () async {
      final a = await add('A');
      final b = await add('B', mac: '00:00:5e:00:53:11');
      final c = await add('C', p: Protocol.ssh);
      await hosts.markConnected(a.id);
      await hosts.update(
        hosts.hosts.firstWhere((h) => h.id == c.id).copyWith(favorite: true),
      );
      final data = shortcuts.widget(l);
      final list = (data['hosts']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(list.map((h) => h['label']), <String>['C', 'A', 'B']);
      expect(list[0]['subtitle'], '10.0.0.1 · SSH');
      expect(list[2]['mac'], '00:00:5e:00:53:11');
      expect(list[1]['mac'], isNull);
      expect(list[2]['relay'], isFalse);
      final labels = data['labels']! as Map<String, Object?>;
      expect(labels['sent'], 'Magic packet sent to {host}');
      expect(b.id, isNotEmpty);
    },
  );

  test('requests queue until taken', () {
    HostRequests.instance
      ..add(HostRequestKind.connect, 'a')
      ..add(HostRequestKind.wake, 'b');
    expect(HostRequests.instance.take(), <(HostRequestKind, String)>[
      (HostRequestKind.connect, 'a'),
      (HostRequestKind.wake, 'b'),
    ]);
    expect(HostRequests.instance.take(), isEmpty);
  });
}
