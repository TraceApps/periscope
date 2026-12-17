import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/wake/mac_finder.dart';

/// A node status response as Windows sends it: the question's name
/// repeated, then two names (OFFICE-PC <00>, WORKGROUP <00>) and the MAC.
Uint8List _windowsReply(int id, List<int> mac, {bool pointer = false}) {
  final b = BytesBuilder()
    ..add(<int>[id >> 8, id & 0xff, 0x84, 0x00, 0, 0, 0, 1, 0, 0, 0, 0]);
  if (pointer) {
    b.add(<int>[0xc0, 0x0c]);
  } else {
    b
      ..addByte(32)
      ..add('CK'.codeUnits)
      ..add(List<int>.filled(30, 0x41))
      ..addByte(0);
  }
  b.add(<int>[0, 0x21, 0, 1, 0, 0, 0, 0]);
  const names = 2;
  final data = BytesBuilder()..addByte(names);
  for (final n in <String>['OFFICE-PC', 'WORKGROUP']) {
    data
      ..add(n.padRight(15).codeUnits)
      ..addByte(0)
      ..add(<int>[0x04, 0x00]);
  }
  data
    ..add(mac)
    ..add(List<int>.filled(40, 0)); // statistics
  final d = data.toBytes();
  b
    ..add(<int>[d.length >> 8, d.length & 0xff])
    ..add(d);
  return b.toBytes();
}

const _office = <int>[0x00, 0x00, 0x5e, 0x00, 0x53, 0x01];

Host _host(String address, {String? jump}) => Host(
  id: 'h',
  label: 'Office',
  address: address,
  protocol: Protocol.rdp,
  port: 3389,
  jumpHostId: jump,
);

void main() {
  test('the request asks for the wildcard name by NBSTAT', () {
    final r = netbiosStatusRequest(0x1234);
    expect(r.sublist(0, 2), <int>[0x12, 0x34]);
    expect(r.length, 12 + 34 + 4);
    expect(String.fromCharCodes(r.sublist(13, 15)), 'CK');
    expect(r.sublist(r.length - 4), <int>[0, 0x21, 0, 1]);
  });

  test('reads the MAC from a Windows reply, with or without a pointer', () {
    expect(parseNetbiosStatus(_windowsReply(1, _office)), '00:00:5e:00:53:01');
    expect(
      parseNetbiosStatus(_windowsReply(1, _office, pointer: true)),
      '00:00:5e:00:53:01',
    );
  });

  test('a truncated reply is no answer, not a crash', () {
    final r = _windowsReply(1, _office);
    expect(parseNetbiosStatus(Uint8List.sublistView(r, 0, 60)), isNull);
  });

  test('LAN addresses only for NetBIOS', () {
    expect(isLanAddress('192.168.50.20'), isTrue);
    expect(isLanAddress('10.0.0.4'), isTrue);
    expect(isLanAddress('172.20.1.1'), isTrue);
    expect(isLanAddress('172.32.1.1'), isFalse);
    expect(isLanAddress('100.101.102.103'), isFalse); // Tailscale
    expect(isLanAddress('8.8.8.8'), isFalse);
  });

  test('ip neigh output', () {
    const out =
        '192.168.50.20 dev br0 lladdr 00:00:5e:00:53:01 REACHABLE\n'
        '192.168.50.30 dev br0  FAILED\n';
    expect(parseIpNeigh(out, '192.168.50.20'), '00:00:5e:00:53:01');
    expect(parseIpNeigh(out, '192.168.50.30'), isNull);
  });

  test('relay command pings then reads the table', () {
    final c = relayArpCommand('192.168.50.20');
    expect(c, contains('ping -c 1 -W 1 192.168.50.20'));
    expect(c, contains('/proc/net/arp'));
  });

  test('a relay on another subnet gives no MAC, not its router\'s', () {
    expect(parseRelayArp('routed\n', '192.168.40.10'), isNull);
    const table =
        'IP address       HW type     Flags       HW address            Mask     Device\n'
        '192.168.40.10       0x1         0x2         00:00:5e:00:53:01     *        br0\n';
    expect(parseRelayArp(table, '192.168.40.10'), '00:00:5e:00:53:01');
  });

  group('finder', () {
    test('stops at the first answer, in order', () async {
      final asked = <String>[];
      final finder = MacFinder(
        arp: (_) async {
          asked.add('arp');
          return null;
        },
        netbios: (_) async {
          asked.add('netbios');
          return '00-00-5E-00-53-01';
        },
        mdns: (_) async {
          asked.add('mdns');
          return null;
        },
      );
      expect(await finder.find(_host('192.168.50.20')), '00:00:5e:00:53:01');
      expect(asked, <String>['arp', 'netbios']);
    });

    test('skips NetBIOS off the LAN, and discards all-zero answers', () async {
      final asked = <String>[];
      final finder = MacFinder(
        arp: (_) async => '00:00:00:00:00:00',
        netbios: (_) async {
          asked.add('netbios');
          return null;
        },
        mdns: (_) async => null,
      );
      expect(await finder.find(_host('100.90.1.2')), isNull);
      expect(asked, isEmpty);
    });

    test('a failing step moves on', () async {
      final finder = MacFinder(
        arp: (_) async => throw StateError('no'),
        netbios: (_) async => throw StateError('no'),
        mdns: (_) async => 'aa:bb:cc:dd:ee:ff',
      );
      expect(await finder.find(_host('192.168.1.9')), 'aa:bb:cc:dd:ee:ff');
    });

    test('a host behind a jump host is not looked for locally', () async {
      var asked = false;
      final finder = MacFinder(
        arp: (_) async {
          asked = true;
          return null;
        },
        netbios: (_) async => null,
        mdns: (_) async => null,
      );
      expect(await finder.find(_host('192.168.1.9', jump: 'j')), isNull);
      expect(asked, isFalse);
    });
  });

  test('a NetBIOS query gets its answer over the network', () async {
    final server = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    server.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = server.receive();
      if (d == null) return;
      final id = d.data[0] << 8 | d.data[1];
      // A stray reply with the wrong id first, which must be ignored.
      server.send(
        _windowsReply(id ^ 1, <int>[1, 2, 3, 4, 5, 6]),
        d.address,
        d.port,
      );
      server.send(_windowsReply(id, _office), d.address, d.port);
    });
    addTearDown(server.close);
    expect(
      await macFromNetbios('127.0.0.1', port: server.port),
      '00:00:5e:00:53:01',
    );
  });

  test('silence is no answer, after the timeout', () async {
    final quiet = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(quiet.close);
    expect(
      await macFromNetbios(
        '127.0.0.1',
        port: quiet.port,
        timeout: const Duration(milliseconds: 300),
      ),
      isNull,
    );
  });
}
