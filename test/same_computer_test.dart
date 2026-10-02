import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/server/same_computer.dart';

ServerDevice device(
  String name, {
  List<String> lan = const <String>[],
  List<String> macs = const <String>[],
}) => ServerDevice(
  id: 1,
  name: name,
  owner: 'Jay',
  group: '',
  fingerprint: 'AB',
  online: true,
  about: const <String, Object?>{},
  lan: lan,
  macs: macs,
);

Host host(String label, String address, {String? mac}) => Host(
  id: label,
  label: label,
  address: address,
  protocol: Protocol.rdp,
  port: 3389,
  macAddress: mac,
);

void main() {
  test('the same machine by MAC, address or name', () {
    final d = device('Desk', lan: ['198.51.100.159'], macs: ['AA:BB:CC:DD:EE:FF']);
    expect(
      sameComputer(host('Whatever', 'x.example', mac: 'aa-bb-cc-dd-ee-ff'), d),
      isTrue,
    );
    expect(sameComputer(host('Whatever', '198.51.100.159'), d), isTrue);
    expect(sameComputer(host(' desk ', 'nowhere'), d), isTrue);
    expect(sameComputer(host('Other', '10.0.9.9'), d), isFalse);
  });

  test('a server computer is never its own local match', () {
    final d = device('Desk');
    final server = Host(
      id: 'server:1',
      label: 'Desk',
      address: 'srv',
      protocol: Protocol.agent,
      port: 443,
    );
    expect(sameComputer(server, d), isFalse);
  });

  test('which hosts are a computer, and which computer a host is', () {
    final d = device('Desk', lan: ['198.51.100.159']);
    final hosts = [host('Desk (RDP)', '198.51.100.159'), host('Lab', '10.0.5.5')];
    expect([for (final h in localHostsFor(d, hosts)) h.label], ['Desk (RDP)']);
    expect(serverComputerFor(hosts.first, [d]), d);
    expect(serverComputerFor(hosts.last, [d]), isNull);
  });
}
