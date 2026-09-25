import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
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
  final router = _h('r', '198.51.100.1');
  final msi = _h('m', '198.51.100.159');
  final hosts = <Host>[router, msi];

  test('the designated router wakes a LAN host with no relay of its own', () {
    expect(wakeRelayFor(msi, hosts, 'r')?.id, 'r');
  });

  test('no router set means broadcast from the device', () {
    expect(wakeRelayFor(msi, hosts, null), isNull);
  });

  test("a host's own Wake Through wins over the router", () {
    final other = _h('o', 'other.lan', protocol: Protocol.ssh);
    final viaOther = _h('m', '198.51.100.159', via: 'o');
    expect(
      wakeRelayFor(viaOther, <Host>[router, other, viaOther], 'r')?.id,
      'o',
    );
  });

  test('the router never wakes itself', () {
    expect(wakeRelayFor(router, hosts, 'r'), isNull);
  });

  test('a Tailscale address is reached directly, not through the router', () {
    final ts = _h('t', '100.101.102.103');
    expect(wakeRelayFor(ts, <Host>[router, ts], 'r'), isNull);
  });
}
