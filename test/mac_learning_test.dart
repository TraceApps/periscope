import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/wake/mac_learning.dart';

Host _h(
  String id,
  String address, {
  Protocol protocol = Protocol.rdp,
  String? mac,
  String? via,
  String? jump,
}) => Host(
  id: id,
  label: id,
  address: address,
  protocol: protocol,
  port: protocol.defaultPort,
  macAddress: mac,
  wakeViaId: via,
  jumpHostId: jump,
);

void main() {
  group('macFromSameMachine', () {
    test('takes the MAC another entry for the same address has', () {
      final screen1 = _h('a', '198.51.100.159', mac: '00:00:5e:00:53:11');
      final screen2 = _h('b', '198.51.100.159');
      expect(
        macFromSameMachine(<Host>[screen1, screen2], screen2),
        '00:00:5e:00:53:11',
      );
    });

    test('ignores other machines and tunneled entries', () {
      final other = _h('a', '198.51.100.160', mac: '00:00:5e:00:53:11');
      final tunneled = _h(
        'c',
        '198.51.100.159',
        mac: '11:22:33:44:55:66',
        jump: 'j',
      );
      final me = _h('b', '198.51.100.159');
      expect(macFromSameMachine(<Host>[other, tunneled, me], me), isNull);
    });
  });

  group('macRelayCandidates', () {
    final target = _h('t', '198.51.100.159', via: 'r');
    final relay = _h('r', 'router.lan', protocol: Protocol.ssh);
    final itself = _h('s', '198.51.100.159', protocol: Protocol.ssh);
    final neighbor = _h('n', '198.51.100.1', protocol: Protocol.ssh);
    final elsewhere = _h('e', '192.0.2.4', protocol: Protocol.ssh);
    final tunneled = _h('j', '198.51.100.5', protocol: Protocol.ssh, jump: 'x');
    final rdp = _h('d', '198.51.100.7');

    test('relay, then the machine itself, then its subnet', () {
      final all = <Host>[
        rdp,
        neighbor,
        elsewhere,
        tunneled,
        itself,
        relay,
        target,
      ];
      expect(
        macRelayCandidates(all, target, '198.51.100.159').map((h) => h.id),
        <String>['r', 's', 'n'],
      );
    });

    test('no subnet neighbors for a Tailscale address', () {
      final ts = _h('t', '100.64.0.9');
      final peer = _h('p', '100.64.0.1', protocol: Protocol.ssh);
      expect(macRelayCandidates(<Host>[ts, peer], ts, '100.64.0.9'), isEmpty);
    });
  });
}
