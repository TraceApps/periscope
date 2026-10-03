import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/backup/host_mirror.dart';
import 'package:periscope/features/backup/mirror_merge.dart';

MirrorHost host({
  String label = 'Desk',
  String address = '10.0.0.5',
  int port = 3389,
  String group = '',
  Map<String, Object?> options = const <String, Object?>{},
  int modified = 0,
}) => MirrorHost(
  id: 'h1',
  label: label,
  protocol: 'rdp',
  address: address,
  port: port,
  username: 'jay',
  group: group,
  options: options,
  modified: modified,
);

Map<String, MirrorHost> one(MirrorHost h) => <String, MirrorHost>{h.id: h};

void main() {
  test('different fields edited in two places both survive', () {
    final base = host(modified: 100);
    final local = host(label: 'Living Room PC', modified: 300);
    final remote = host(
      options: {
        'notes': 'BIOS is F2',
        'tags': ['tv'],
      },
      modified: 200,
    );
    final m = mergeMirror(one(base), one(local), one(remote));
    final merged = m.hosts['h1']!;
    expect(merged.label, 'Living Room PC');
    expect(merged.options['notes'], 'BIOS is F2');
    expect(merged.options['tags'], ['tv']);
    expect(merged.modified, 300);
    expect(m.notes.where((n) => n.kind == 'clash'), isEmpty);
    expect(m.notes.singleWhere((n) => n.kind == 'out').fields, ['label']);
    expect(
      m.notes.singleWhere((n) => n.kind == 'in').fields,
      containsAll(['notes', 'tags']),
    );
  });

  test('the same field changed in both: the newer edit wins and says why', () {
    final base = host(options: {'notes': 'old'}, modified: 100);
    final deviceNewer = mergeMirror(
      one(base),
      one(host(options: {'notes': 'phone'}, modified: 500)),
      one(host(options: {'notes': 'web'}, modified: 400)),
    );
    expect(deviceNewer.hosts['h1']!.options['notes'], 'phone');
    final n = deviceNewer.notes.single;
    expect((n.kind, n.field, n.kept), ('clash', 'notes', Side.device));
    expect((n.keptValue, n.otherValue), ('phone', 'web'));
    expect(n.byTime, isTrue);

    final webNewer = mergeMirror(
      one(base),
      one(host(options: {'notes': 'phone'}, modified: 300)),
      one(host(options: {'notes': 'web'}, modified: 400)),
    );
    expect(webNewer.hosts['h1']!.options['notes'], 'web');
    expect(webNewer.notes.single.kept, Side.web);
    expect(webNewer.notes.single.byTime, isTrue);

    // Times that can't tell them apart: the web console, the copy every
    // device shares, wins.
    final unknown = mergeMirror(
      one(base),
      one(host(options: {'notes': 'phone'})),
      one(host(options: {'notes': 'web'})),
    );
    expect(unknown.hosts['h1']!.options['notes'], 'web');
    expect(unknown.notes.single.byTime, isFalse);
  });

  test('a clash on one field leaves the others to merge', () {
    final base = host(modified: 100);
    final m = mergeMirror(
      one(base),
      one(host(label: 'Phone name', port: 3390, modified: 500)),
      one(host(label: 'Web name', group: 'Home', modified: 400)),
    );
    final merged = m.hosts['h1']!;
    expect(merged.label, 'Phone name');
    expect(merged.port, 3390);
    expect(merged.group, 'Home');
    expect(m.notes.where((n) => n.kind == 'clash').length, 1);
  });

  test('a delete wins over an untouched copy, but not over an edit', () {
    final base = host(modified: 100);
    final gone = mergeMirror(one(base), <String, MirrorHost>{}, one(base));
    expect(gone.hosts, isEmpty);
    expect(gone.notes.single.kind, 'removed');
    expect(gone.notes.single.kept, Side.device);

    final edited = mergeMirror(
      one(base),
      <String, MirrorHost>{},
      one(host(label: 'Edited on the web', modified: 300)),
    );
    expect(edited.hosts['h1']!.label, 'Edited on the web');
    expect(edited.notes.single.kind, 'kept');
    expect(edited.notes.single.kept, Side.web);

    final webDeleted = mergeMirror(
      one(base),
      one(host(label: 'Edited here', modified: 300)),
      <String, MirrorHost>{},
    );
    expect(webDeleted.hosts['h1']!.label, 'Edited here');
    expect(webDeleted.notes.single.kept, Side.device);
  });

  test('a host new on both sides settles field by field by time', () {
    final m = mergeMirror(
      <String, MirrorHost>{},
      one(host(address: '10.0.0.5', modified: 200)),
      one(host(address: '10.0.0.9', modified: 100)),
    );
    expect(m.hosts['h1']!.address, '10.0.0.5');
    expect(m.notes.single.field, 'address');
  });

  test('the system a host runs is never a difference', () {
    final a = host(
      options: {
        'os': {'id': 'arch', 'name': 'Arch Linux'},
      },
    );
    final b = host(
      options: {
        'os': {'id': 'linux', 'name': 'Linux'},
      },
    );
    expect(a.sameAs(b), isTrue);
    final m = mergeMirror(one(a), one(a), one(b));
    expect(m.notes, isEmpty);
  });

  test('a clash can be turned around field by field', () {
    final h = host(
      options: {
        'notes': 'web',
        'tags': ['a'],
      },
    );
    final back = withField(h, 'notes', 'phone');
    expect(back.options['notes'], 'phone');
    expect(back.options['tags'], ['a']);
    expect(withField(h, 'notes', null).options.containsKey('notes'), isFalse);
    expect(withField(h, 'port', 22).port, 22);
    expect(withField(h, 'label', 'New').label, 'New');
  });

  test('the history keeps the newest hundred and survives a restart', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-log');
    addTearDown(() => dir.deleteSync(recursive: true));
    final log = MirrorLog(File('${dir.path}/log.json'));
    expect(log.read(), isEmpty);
    await log.add([
      for (var i = 0; i < 120; i++)
        MirrorNote(
          at: DateTime(2026, 10, 2, 12, 0, i),
          kind: 'clash',
          hostId: 'h$i',
          host: 'Host $i',
          field: 'notes',
          kept: Side.web,
          keptValue: 'w',
          otherValue: 'p',
          keptAt: 5,
          otherAt: 3,
        ),
    ]);
    final read = log.read();
    expect(read.length, MirrorLog.keep);
    expect(read.first.hostId, 'h119');
    expect(read.first.kept, Side.web);
    expect(read.first.keptValue, 'w');
    await log.replace(read.first, read.first.asUndone());
    expect(log.read().first.undone, isTrue);
    await log.clear();
    expect(log.read(), isEmpty);
  });
}
