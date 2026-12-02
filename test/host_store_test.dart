import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/terminal/known_hosts.dart';

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('periscope_test_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('HostStore', () {
    test('round-trips hosts through disk', () async {
      final a = HostStore(directoryOverride: tmp);
      await a.load();
      await a.add(
        label: 'Desk',
        address: '198.51.100.159',
        protocol: Protocol.rdp,
        port: 33892,
        macAddress: '2C-F0-5D-0E-37-16',
        tags: <String>['homelab'],
      );

      final b = HostStore(directoryOverride: tmp);
      await b.load();

      expect(b.hosts, hasLength(1));
      final host = b.hosts.single;
      expect(host.label, 'Desk');
      expect(host.port, 33892);
      expect(host.protocol, Protocol.rdp);
      expect(host.tags, <String>['homelab']);
      // Normalized on the way in, so every consumer sees one form.
      expect(host.macAddress, '00:00:5e:00:53:11');
    });

    test('tags from before the one tag rule are cleaned as the list loads, '
        'once, and whoever writes them after', () async {
      // As an older app kept them: free text.
      File('${tmp.path}/hosts.json').writeAsStringSync(
        '[{"id":"h1","label":"Desk","address":"192.0.2.10","protocol":"ssh",'
        '"port":22,"tags":["Home Lab","NAS","home lab"],'
        '"modified":"2026-10-01T00:00:00.000Z"}]',
      );
      final a = HostStore(directoryOverride: tmp);
      await a.load();
      expect(a.hosts.single.tags, <String>['home-lab', 'nas']);
      // Not an edit of the person's: its time stays, so sync doesn't see
      // a change that would win over a real one.
      expect(a.hosts.single.modified?.toUtc(), DateTime.utc(2026, 10));
      // Written back, so it's done once.
      expect(
        File('${tmp.path}/hosts.json').readAsStringSync(),
        contains('"home-lab"'),
      );
      // An edit, a backup brought in: the same rule.
      await a.update(a.hosts.single.copyWith(tags: <String>['Web Server']));
      expect(a.hosts.single.tags, <String>['web-server']);
      await a.restore(<Host>[
        const Host(
          id: 'h2',
          label: 'Pi',
          address: '192.0.2.11',
          protocol: Protocol.ssh,
          port: 22,
          tags: <String>['#Lab'],
        ),
      ]);
      expect(a.hosts.last.tags, <String>['lab']);
    });

    test('defaults the port to the protocol default when omitted', () async {
      final store = HostStore(directoryOverride: tmp);
      await store.load();
      final h = await store.add(
        label: 'Box',
        address: 'example.test',
        protocol: Protocol.ssh,
      );
      expect(h.port, 22);
    });

    test('survives a corrupt file instead of throwing on launch', () async {
      File('${tmp.path}${Platform.pathSeparator}hosts.json')
          .writeAsStringSync('{ this is not json');

      final store = HostStore(directoryOverride: tmp);
      await store.load();

      expect(store.isLoaded, isTrue);
      expect(store.hosts, isEmpty);
      expect(
        store.loadError,
        isNotNull,
        reason: 'the failure should be surfaced, not swallowed',
      );
    });

    test('a duplicate is "{name} Copy", not a favorite, next to it', () async {
      final store = HostStore(directoryOverride: tmp);
      await store.load();
      final h = await store.add(
        label: 'Desk',
        address: '192.0.2.10',
        protocol: Protocol.rdp,
      );
      await store.update(h.copyWith(favorite: true));
      final copy = await store.duplicate(store.hosts.single);
      expect(copy.label, 'Desk Copy');
      expect(copy.favorite, isFalse);
      expect(store.hosts.first.favorite, isTrue);
      expect(store.hosts.map((x) => x.label), <String>['Desk', 'Desk Copy']);
    });

    test('removing a host persists the removal', () async {
      final store = HostStore(directoryOverride: tmp);
      await store.load();
      final h = await store.add(
        label: 'Gone',
        address: '1.2.3.4',
        protocol: Protocol.vnc,
      );
      await store.remove(h.id);

      final reloaded = HostStore(directoryOverride: tmp);
      await reloaded.load();
      expect(reloaded.hosts, isEmpty);
    });

    test('collects tags across hosts, sorted and deduplicated', () async {
      final store = HostStore(directoryOverride: tmp);
      await store.load();
      await store.add(
        label: 'A',
        address: 'a',
        protocol: Protocol.ssh,
        tags: <String>['work', 'homelab'],
      );
      await store.add(
        label: 'B',
        address: 'b',
        protocol: Protocol.ssh,
        tags: <String>['homelab'],
      );
      expect(store.allTags, <String>['homelab', 'work']);
    });
  });

  group('KnownHosts', () {
    test('an unseen endpoint has no fingerprint', () async {
      final kh = KnownHosts(directoryOverride: tmp);
      await kh.load();
      expect(kh.fingerprintFor('example.test:22'), isNull);
    });

    test('trusted keys persist across instances', () async {
      final a = KnownHosts(directoryOverride: tmp);
      await a.load();
      await a.trust('example.test:22', 'SHA256:abc');

      final b = KnownHosts(directoryOverride: tmp);
      await b.load();
      expect(b.fingerprintFor('example.test:22'), 'SHA256:abc');
    });

    test(
      'a damaged file fails closed, treating every host as unknown',
      () async {
        File('${tmp.path}${Platform.pathSeparator}known_hosts.json')
            .writeAsStringSync('garbage');

        final kh = KnownHosts(directoryOverride: tmp);
        await kh.load();
        // Fails closed: unknown means prompt, never means trust silently.
        expect(kh.fingerprintFor('example.test:22'), isNull);
      },
    );

    test('forgetting a key removes it', () async {
      final kh = KnownHosts(directoryOverride: tmp);
      await kh.load();
      await kh.trust('a:22', 'SHA256:one');
      await kh.forget('a:22');
      expect(kh.fingerprintFor('a:22'), isNull);
    });
  });
}
