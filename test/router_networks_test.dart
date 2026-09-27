import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/wake/router_networks.dart';
import 'package:periscope/features/wake/wake_sender.dart';

// As an ASUS router with a guest VLAN prints them: `ip -4 -o addr show`.
const _asusIp = '''
1: lo    inet 127.0.0.1/8 scope host lo\\       valid_lft forever preferred_lft forever
2: eth0    inet 203.0.113.7/24 brd 203.0.113.255 scope global eth0\\       valid_lft forever preferred_lft forever
5: br0    inet 192.168.50.1/24 brd 192.168.50.255 scope global br0\\       valid_lft forever preferred_lft forever
9: br1    inet 192.168.101.1/24 brd 192.168.101.255 scope global br1\\       valid_lft forever preferred_lft forever
12: tailscale0    inet 100.90.1.2/32 scope global tailscale0\\       valid_lft forever preferred_lft forever
''';

// BusyBox ifconfig, on firmware without `ip`.
const _busybox = '''
br0       Link encap:Ethernet  HWaddr 00:11:22:33:44:55
          inet addr:198.51.100.1  Bcast:198.51.100.255  Mask:255.255.255.0
          UP BROADCAST RUNNING MULTICAST  MTU:1500  Metric:1

vlan20    Link encap:Ethernet  HWaddr 00:11:22:33:44:56
          inet addr:10.0.20.1  Bcast:10.0.20.255  Mask:255.255.255.0

lo        Link encap:Local Loopback
          inet addr:127.0.0.1  Mask:255.0.0.0
''';

// net-tools ifconfig, as a Linux server prints it.
const _netTools = '''
enp3s0: flags=4163<UP,BROADCAST,RUNNING,MULTICAST>  mtu 1500
        inet 172.20.4.10  netmask 255.255.252.0  broadcast 172.20.7.255
        ether 00:11:22:33:44:57  txqueuelen 1000  (Ethernet)

lo: flags=73<UP,LOOPBACK,RUNNING>  mtu 65536
        inet 127.0.0.1  netmask 255.0.0.0
''';

void main() {
  test('networks parse and match', () {
    final n = Ipv4Net.tryParse('192.168.20.7/24')!;
    expect('$n', '192.168.20.0/24');
    expect(n.contains(ipv4ToInt('192.168.20.200')!), isTrue);
    expect(n.contains(ipv4ToInt('192.168.21.1')!), isFalse);
    expect(intToIpv4(n.broadcast), '192.168.20.255');
    expect(Ipv4Net.tryParse('192.168.1.300/24'), isNull);
    expect(Ipv4Net.tryParse('10.0.0.0/33'), isNull);
    expect('${Ipv4Net.tryParse('10.1.2.3')}', '10.1.2.3/32');
  });

  test("ip's one-line output gives every interface and its network", () {
    final i = parseRouterInterfaces(_asusIp);
    expect(i.map((x) => '${x.name} ${x.net}'), <String>[
      'lo 127.0.0.0/8',
      'eth0 203.0.113.0/24',
      'br0 192.168.50.0/24',
      'br1 192.168.101.0/24',
      'tailscale0 100.90.1.2/32',
    ]);
    // Only the LAN sides: not the internet, loopback or Tailscale.
    expect(lanNetworks(i).map((n) => '$n'), <String>[
      '192.168.50.0/24',
      '192.168.101.0/24',
    ]);
  });

  test('both kinds of ifconfig output parse', () {
    expect(
      parseRouterInterfaces(_busybox).map((x) => '${x.name} ${x.net}'),
      <String>['br0 198.51.100.0/24', 'vlan20 10.0.20.0/24', 'lo 127.0.0.0/8'],
    );
    expect(
      parseRouterInterfaces(_netTools).map((x) => '${x.name} ${x.net}'),
      <String>['enp3s0 172.20.4.0/22', 'lo 127.0.0.0/8'],
    );
  });

  test("a server's container bridges aren't networks to wake on", () {
    const docker = '''
2: enp37s0    inet 198.51.100.159/24 brd 198.51.100.255 scope global enp37s0
3: virbr0    inet 192.168.122.1/24 brd 192.168.122.255 scope global virbr0
4: docker0    inet 172.17.0.1/16 brd 172.17.255.255 scope global docker0
5: br-5016369055c5    inet 172.20.0.1/16 brd 172.20.255.255 scope global br-5016369055c5
''';
    final i = parseRouterInterfaces(docker);
    expect(lanNetworks(i).map((n) => '$n'), <String>['198.51.100.0/24']);
    expect(interfacesToWake(i, null).map((x) => x.name), <String>['enp37s0']);
  });

  test('ip and ifconfig together list each interface once', () {
    final both = parseRouterInterfaces('$_busybox\n$_busybox');
    expect(both.length, 3);
  });

  test('a name that could run something is dropped', () {
    final i = parseRouterInterfaces(
      r'3: br0;reboot    inet 192.168.1.1/24 brd 192.168.1.255 scope global x',
    );
    expect(i, isEmpty);
  });

  test('the machine on a VLAN is woken on that side of the router', () {
    final i = parseRouterInterfaces(_asusIp);
    final vlan = interfacesToWake(i, ipv4ToInt('192.168.101.23'));
    expect(vlan.map((x) => x.name), <String>['br1']);
    // Unknown, or on none of them: every LAN side.
    expect(interfacesToWake(i, null).map((x) => x.name), <String>[
      'br0',
      'br1',
    ]);
    expect(
      interfacesToWake(i, ipv4ToInt('172.16.1.1')).map((x) => x.name),
      <String>['br0', 'br1'],
    );
  });

  test(
    'the router list saves, loads, and starts from the old single one',
    () async {
      final dir = Directory.systemTemp.createTempSync('periscope-routers-');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/settings.json')
          .writeAsStringSync('{"wakeRouterId":"r1"}');
      final s = SettingsStore(directoryOverride: dir);
      await s.load();
      expect(s.wakeRouters.map((r) => r.id), <String>['r1']);

      await s.setWakeRouters(<WakeRouterEntry>[
        ...s.wakeRouters,
        WakeRouterEntry(
          'r2',
          networks: <Ipv4Net>[Ipv4Net.tryParse('10.8.0.0/16')!],
          manual: true,
        ),
      ]);
      final again = SettingsStore(directoryOverride: dir);
      await again.load();
      final r = again.wakeRouters;
      expect(r.map((x) => x.id), <String>['r1', 'r2']);
      expect('${r[1].networks.single}', '10.8.0.0/16');
      expect(r[1].manual, isTrue);
      // Belongs to this device's networks: not carried in a backup.
      expect(again.exportable().containsKey('wakeRouters'), isFalse);
      expect(again.exportable().containsKey('wakeRouterId'), isFalse);
    },
  );

  group('the relay command', () {
    late Directory dir;
    late File log;

    // An ether-wake that logs where it was asked to send, as on a router.
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('periscope-wake-');
      log = File('${dir.path}/called');
      File('${dir.path}/ether-wake')
          .writeAsStringSync('#!/bin/sh\necho "\$@" >> ${log.path}\n');
      await Process.run('chmod', <String>['+x', '${dir.path}/ether-wake']);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<ProcessResult> run(String command) => Process.run(
      '/bin/sh',
      <String>['-c', command],
      environment: <String, String>{'PATH': '/nonexistent'},
      includeParentEnvironment: false,
    );

    test('sends on the VLAN interface, not just the main LAN', () async {
      final out = await run(
        relayWakeCommand(
          '02:00:00:00:00:01',
          interfaces: <String>['br1'],
          broadcasts: <String>['192.168.101.255'],
          extraPath: dir.path,
        ),
      );
      expect(out.exitCode, 0, reason: '${out.stderr}');
      expect(log.readAsLinesSync(), <String>['-i br1 02:00:00:00:00:01']);
    });

    test('with no match, sends on every LAN side', () async {
      final out = await run(
        relayWakeCommand(
          '02:00:00:00:00:01',
          interfaces: <String>['br0', 'br1'],
          broadcasts: <String>['192.168.50.255', '192.168.101.255'],
          extraPath: dir.path,
        ),
      );
      expect(out.exitCode, 0, reason: '${out.stderr}');
      expect(log.readAsLinesSync(), <String>[
        '-i br0 02:00:00:00:00:01',
        '-i br1 02:00:00:00:00:01',
      ]);
    });

    test('refuses names and addresses that could run something', () {
      expect(
        () =>
            relayWakeCommand('02:00:00:00:00:01', interfaces: <String>['a;b']),
        throwsArgumentError,
      );
      expect(
        () => relayWakeCommand(
          '02:00:00:00:00:01',
          broadcasts: <String>[r'1.2.3.4$(x)'],
        ),
        throwsArgumentError,
      );
    });
  }, skip: !Platform.isLinux);
}
