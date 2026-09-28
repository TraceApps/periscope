import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/model/host_os.dart';

HostOs _os(String id) =>
    HostOs(id: id, name: id, source: OsSource.hint, checked: DateTime(2026));

void main() {
  late ServerSocket server;
  var knocks = 0;

  setUp(() async {
    knocks = 0;
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((s) {
      knocks++;
      s.destroy();
    });
  });
  tearDown(() => server.close());

  Host host(Protocol protocol, {HostOs? os}) => Host(
    id: 'h',
    label: 'h',
    address: '127.0.0.1',
    protocol: protocol,
    port: server.port,
    os: os,
  );

  Future<(Reachability, int)> probe(Host h, {required bool? pings}) async {
    final r = await ReachabilityProbe(ping: (_) async => pings).probe(h);
    // The listener sees a knock a moment after it lands.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return (r, knocks);
  }

  test('a Linux desktop that answers ping is never knocked on', () async {
    // krdp would announce a session for the knock.
    expect(await probe(host(Protocol.rdp, os: _os('arch')), pings: true), (
      Reachability.reachable,
      0,
    ));
    expect(await probe(host(Protocol.vnc), pings: true), (
      Reachability.reachable,
      0,
    ));
  });

  test('no reply to ping, or no ping here: the port decides', () async {
    expect(await probe(host(Protocol.rdp, os: _os('arch')), pings: false), (
      Reachability.reachable,
      1,
    ));
    expect(await probe(host(Protocol.rdp, os: _os('arch')), pings: null), (
      Reachability.reachable,
      2,
    ));
  });

  test('Windows, and SSH, are knocked on as ever', () async {
    expect(await probe(host(Protocol.rdp, os: _os('windows')), pings: true), (
      Reachability.reachable,
      1,
    ));
    expect(await probe(host(Protocol.ssh), pings: true), (
      Reachability.reachable,
      2,
    ));
  });

  test('the system ping answers for this machine', () async {
    expect(await pingOnce('127.0.0.1'), anyOf(isTrue, isNull));
  });
}
