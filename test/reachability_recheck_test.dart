// The minute's rechecks knock as little as they can (the server's reach.rs
// does the same): a local listener counts the knocks a host's port gets.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';

void main() {
  late ServerSocket listener;
  var knocks = 0;

  setUp(() async {
    knocks = 0;
    listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    listener.listen((s) {
      knocks++;
      s.destroy();
    });
  });
  tearDown(() => listener.close());

  Host host(Protocol protocol, {String id = 'h'}) => Host(
    id: id,
    label: 'Desk',
    address: '127.0.0.1',
    protocol: protocol,
    port: listener.port,
  );

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));

  test('SSH that answers ping is knocked once, then only pinged', () async {
    var pings = 0;
    final probe = ReachabilityProbe(ping: (_) async {
      pings++;
      return true;
    });
    final memory = ProbeMemory();
    final ssh = host(Protocol.ssh);
    expect((await probe.probeAll(<Host>[ssh], memory: memory))['h'], Reachability.reachable);
    for (var i = 0; i < 10; i++) {
      expect(
        (await probe.probeAll(<Host>[ssh], memory: memory, recheck: true))['h'],
        Reachability.reachable,
      );
    }
    await settle();
    expect((knocks, pings), (1, 11));
    // Pull to refresh (or launch): checked fully again.
    await probe.probeAll(<Host>[ssh], memory: memory);
    await settle();
    expect(knocks, 2);
  });

  test('where ping can\'t run, a Linux desktop is unknown between checks, '
      'never knocked; SSH is knocked', () async {
    final probe = ReachabilityProbe(ping: (_) async => null);
    final memory = ProbeMemory();
    final rdp = host(Protocol.rdp);
    expect((await probe.probeAll(<Host>[rdp], memory: memory))['h'], Reachability.reachable);
    await settle();
    expect(knocks, 1);
    expect(
      (await probe.probeAll(<Host>[rdp], memory: memory, recheck: true))['h'],
      Reachability.untold,
    );
    await settle();
    expect(knocks, 1);
    final ssh = host(Protocol.ssh, id: 's');
    await probe.probeAll(<Host>[ssh], memory: memory);
    await probe.probeAll(<Host>[ssh], memory: memory, recheck: true);
    await settle();
    expect(knocks, 3);
  });

  test('a host whose port changed is a new question, checked fully', () async {
    final probe = ReachabilityProbe(ping: (_) async => true);
    final memory = ProbeMemory();
    final ssh = host(Protocol.ssh);
    await probe.probeAll(<Host>[ssh], memory: memory);
    await settle();
    expect(knocks, 1);
    // Moved to a port nothing listens on: a ping still answers, but the
    // minute's recheck doesn't trust the old answer.
    final moved = ssh.copyWith(port: 1);
    expect(
      (await probe.probeAll(<Host>[moved], memory: memory, recheck: true))['h'],
      Reachability.unreachable,
    );
  });

  test('the wait for a wake goes by the port, not a ping\'s reply', () async {
    final probe = ReachabilityProbe(ping: (_) async => true);
    final rdp = host(Protocol.rdp);
    final closed = rdp.copyWith(port: 1);
    // A ping answers, the desktop doesn't listen yet: not up.
    expect(await probe.port(closed), Reachability.unreachable);
    expect(await probe.probe(closed), Reachability.reachable);
    expect(await probe.port(rdp), Reachability.reachable);
  });
}
