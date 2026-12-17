import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/wake/router_networks.dart';
import 'package:periscope/features/wake/wake_relay.dart';

Host _h(
  String id,
  String address, {
  String? via,
  Protocol protocol = Protocol.rdp,
}) => Host(
  id: id,
  label: id,
  address: address,
  protocol: protocol,
  port: protocol.defaultPort,
  wakeViaId: via,
);

void main() {
  final router = _h('r', '192.168.40.1');
  final office = _h('m', '192.168.40.10');
  final hosts = <Host>[router, office];
  const r = <WakeRouterEntry>[WakeRouterEntry('r')];

  test('the designated router wakes a LAN host with no relay of its own', () {
    expect(wakeRelayFor(office, hosts, r)?.id, 'r');
  });

  test('no router set means broadcast from the device', () {
    expect(wakeRelayFor(office, hosts, const []), isNull);
  });

  test("a host's own Wake Through wins over the router", () {
    final other = _h('o', 'other.lan', protocol: Protocol.ssh);
    final viaOther = _h('m', '192.168.40.10', via: 'o');
    expect(wakeRelayFor(viaOther, <Host>[router, other, viaOther], r)?.id, 'o');
  });

  test('the router never wakes itself', () {
    expect(wakeRelayFor(router, hosts, r), isNull);
  });

  test('a Tailscale address is reached directly, not through the router', () {
    final ts = _h('t', '100.101.102.103');
    expect(wakeRelayFor(ts, <Host>[router, ts], r), isNull);
  });

  group('several routers', () {
    final home = _h('home', '192.168.1.1', protocol: Protocol.ssh);
    final cabin = _h('cabin', 'cabin.example.net', protocol: Protocol.ssh);
    final routers = <WakeRouterEntry>[
      WakeRouterEntry(
        'home',
        networks: <Ipv4Net>[
          Ipv4Net.tryParse('192.168.1.0/24')!,
          Ipv4Net.tryParse('192.168.20.0/24')!,
        ],
      ),
      WakeRouterEntry(
        'cabin',
        networks: <Ipv4Net>[Ipv4Net.tryParse('10.8.0.0/16')!],
      ),
    ];
    String? via(Host h, {int? resolved}) => wakeRelayFor(
      h,
      <Host>[home, cabin, h],
      routers,
      resolved: resolved,
    )?.id;

    test('each machine wakes through the router serving its network', () {
      expect(via(_h('pc', '192.168.1.50')), 'home');
      expect(via(_h('nas', '192.168.20.9')), 'home', reason: 'a VLAN');
      expect(via(_h('tv', '10.8.3.4')), 'cabin');
    });

    test('a name matches by what it resolves to', () {
      expect(
        via(_h('tv', 'tv.cabin'), resolved: ipv4ToInt('10.8.3.4')),
        'cabin',
      );
    });

    test('a known address no router serves is woken from this device', () {
      // Most likely on the network this device is on, where a broadcast
      // from here reaches it and a far router can't.
      expect(via(_h('x', '172.16.0.5')), isNull);
    });

    test('an unknown address goes to the first router', () {
      expect(via(_h('x', 'somewhere.example')), 'home');
    });

    test('while a router\'s networks are unread, the first still wakes', () {
      final unread = <WakeRouterEntry>[
        const WakeRouterEntry('home'),
        routers[1],
      ];
      final pc = _h('x', '172.16.0.5');
      expect(wakeRelayFor(pc, <Host>[home, cabin, pc], unread)?.id, 'home');
    });

    test("a router whose networks aren't known serves its own /24", () {
      final plain = <WakeRouterEntry>[
        const WakeRouterEntry('home'),
        const WakeRouterEntry('cabin2'),
      ];
      final cabin2 = _h('cabin2', '10.9.9.1', protocol: Protocol.ssh);
      final pc = _h('pc', '10.9.9.40');
      expect(wakeRelayFor(pc, <Host>[home, cabin2, pc], plain)?.id, 'cabin2');
    });

    test("a router isn't woken through another router", () {
      expect(via(cabin), isNull);
    });
  });
}
