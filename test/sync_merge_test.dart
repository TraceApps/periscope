import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/backup/backup.dart';
import 'package:periscope/features/backup/sync_merge.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/terminal/snippets.dart';

Host host(
  String id,
  String label, {
  String address = '10.0.0.1',
  DateTime? last,
}) => Host.fromJson(<String, Object?>{
  'id': id,
  'label': label,
  'address': address,
  'protocol': 'rdp',
  'port': 3389,
  'lastConnected': last?.toIso8601String(),
});

Backup backup(
  List<Host> hosts, {
  Map<String, String> passwords = const {},
  List<Snippet> snippets = const [],
}) => Backup(
  created: DateTime(2026),
  hosts: hosts,
  passwords: passwords,
  snippets: snippets,
);

List<String> labels(Backup b) => [for (final h in b.hosts) h.label]..sort();

void main() {
  final a = host('a', 'Alpha');
  final b = host('b', 'Beta');

  Backup merge(
    Backup base,
    Backup local,
    Backup remote, {
    bool secrets = true,
  }) => mergeBackups(
    base,
    local,
    remote,
    withSecrets: secrets,
    now: DateTime(2026, 1, 1),
  );

  test('hosts added on each side are both kept', () {
    final m = merge(
      backup([a]),
      backup([a, host('c', 'Mine')]),
      backup([a, host('d', 'Theirs')]),
    );
    expect(labels(m), ['Alpha', 'Mine', 'Theirs']);
  });

  test('an edit on one side goes through, whichever side', () {
    final edited = host('a', 'Alpha 2');
    expect(labels(merge(backup([a]), backup([edited]), backup([a]))), [
      'Alpha 2',
    ]);
    expect(labels(merge(backup([a]), backup([a]), backup([edited]))), [
      'Alpha 2',
    ]);
  });

  test('a delete goes through when the other side did not touch it', () {
    expect(labels(merge(backup([a, b]), backup([a]), backup([a, b]))), [
      'Alpha',
    ]);
    expect(labels(merge(backup([a, b]), backup([a, b]), backup([b]))), [
      'Beta',
    ]);
  });

  test('an edit beats a delete', () {
    final edited = host('a', 'Alpha 2');
    expect(labels(merge(backup([a, b]), backup([b]), backup([edited, b]))), [
      'Alpha 2',
      'Beta',
    ]);
    expect(labels(merge(backup([a, b]), backup([edited, b]), backup([b]))), [
      'Alpha 2',
      'Beta',
    ]);
  });

  test('both sides deleting it is a delete', () {
    expect(labels(merge(backup([a, b]), backup([b]), backup([b]))), ['Beta']);
  });

  test(
    'the same host edited both ways keeps the server copy and this device copy',
    () {
      final mine = host('a', 'Mine', address: '10.0.0.2');
      final theirs = host('a', 'Theirs', address: '10.0.0.3');
      final m = merge(
        backup([a], passwords: {'a': 'old'}),
        backup([mine], passwords: {'a': 'mine-pw'}),
        backup([theirs], passwords: {'a': 'their-pw'}),
      );
      expect(labels(m), ['Mine (this device)', 'Theirs']);
      final copy = m.hosts.firstWhere((h) => h.label == 'Mine (this device)');
      expect(m.passwords['a'], 'their-pw');
      expect(m.passwords[copy.id], 'mine-pw');
    },
  );

  test('connecting to a host is not an edit', () {
    final connected = host('a', 'Alpha', last: DateTime(2026, 3, 1));
    final edited = host('a', 'Alpha 2');
    // One device only connected, the other edited: the edit goes through.
    final m = merge(backup([a]), backup([connected]), backup([edited]));
    expect(labels(m), ['Alpha 2']);
    expect(
      differs(backup([a]), backup([connected]), withSecrets: true),
      isFalse,
    );
    expect(differs(backup([a]), backup([edited]), withSecrets: true), isTrue);
  });

  test('a saved password changing counts, and only with secrets', () {
    expect(
      differs(
        backup([a]),
        backup([a], passwords: {'a': 'x'}),
        withSecrets: true,
      ),
      isTrue,
    );
    expect(
      differs(
        backup([a]),
        backup([a], passwords: {'a': 'x'}),
        withSecrets: false,
      ),
      isFalse,
    );
  });

  test('without secrets, the server\'s pass through untouched', () {
    // A device that doesn't sync passwords and keys has none of its own to
    // offer (its 'x' here is never sent), and must not drop the server's:
    // the devices that sync them would read that as a deletion.
    final m = merge(
      backup([a]),
      backup([a], passwords: {'a': 'x'}),
      backup([a], passwords: {'a': 'y'}),
      secrets: false,
    );
    expect(m.passwords, {'a': 'y'});
  });

  test('Sync Now by hand keeps the server\'s delete marks and adds its own', () {
    final now = DateTime(2026, 12, 3);
    final server = Backup(
      created: DateTime(2026),
      hosts: [a],
      removed: {'gone-elsewhere': now.millisecondsSinceEpoch - 1000},
    );
    final pushed = carryThrough(
      backup([a]),
      server,
      withSecrets: true,
      withSettings: true,
      removedHere: {'b'},
      now: now,
    );
    expect(pushed.removed.keys.toSet(), {'gone-elsewhere', 'b'});
  });

  test('snippets merge the same way', () {
    const s1 = Snippet(id: 's1', name: 'Up', command: 'uptime');
    const s2 = Snippet(id: 's2', name: 'Df', command: 'df -h');
    final m = merge(
      backup([], snippets: [s1]),
      backup([], snippets: [s1, s2]),
      backup([], snippets: []),
    );
    expect([for (final s in m.snippets) s.id], ['s2']);
  });

  test('settings: the newer choice wins, one never chosen loses', () {
    final m = mergeSettings(
      {
        'a': 1,
        'b': 1,
        'c': 1,
        '_changed': {'a': 10, 'b': 5, 'c': 0},
      },
      {
        'a': 2,
        'b': 2,
        'c': 2,
        'd': 4,
        '_changed': {'a': 5, 'b': 10, 'c': 7},
      },
    );
    expect(m['a'], 1);
    expect(m['b'], 2);
    expect(m['c'], 2);
    expect(m['d'], 4);
    expect((m['_changed'] as Map)['b'], 10);
  });

  test('settings: nothing on the server leaves this device\'s', () {
    expect(mergeSettings({'a': 1}, null), {'a': 1});
  });
}
