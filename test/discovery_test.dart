import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/features/discovery/network_scan.dart';
import 'package:periscope/features/discovery/tailscale.dart';
import 'package:periscope/features/hosts/model/host.dart';

void main() {
  group('network', () {
    test('ports map to protocols by convention', () {
      expect(protocolForPort(22), Protocol.ssh);
      expect(protocolForPort(3389), Protocol.rdp);
      expect(protocolForPort(5901), Protocol.vnc);
      expect(protocolForPort(80), isNull);
    });

    test('only RFC 1918 addresses are swept', () {
      expect(isPrivateIPv4('192.168.40.10'), isTrue);
      expect(isPrivateIPv4('172.20.1.1'), isTrue);
      expect(isPrivateIPv4('192.168.1.5'), isTrue);
      expect(isPrivateIPv4('172.32.0.1'), isFalse);
      expect(isPrivateIPv4('100.101.1.2'), isFalse);
      expect(isPrivateIPv4('8.8.8.8'), isFalse);
    });

    test('container and VM bridges are not swept', () {
      for (final name in <String>[
        'docker0',
        'br-5016369055c5',
        'virbr0',
        'veth12',
        'tailscale0',
      ]) {
        expect(isVirtualInterface(name), isTrue, reason: name);
      }
      for (final name in <String>['enp37s0', 'wlan0', 'eth0', 'en0']) {
        expect(isVirtualInterface(name), isFalse, reason: name);
      }
    });

    test('Avahi workstation names carry the MAC address', () {
      expect(
        parseWorkstation(
          'OFFICE-PC-LINUX [00:00:5e:00:53:04]._workstation._tcp.local',
        ),
        ('OFFICE-PC-LINUX', '00:00:5e:00:53:04'),
      );
      expect(parseWorkstation('printer._ipp._tcp.local'), isNull);
    });

    test('a sweep finds what is listening and ignores what is not', () async {
      final ssh = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(ssh.close);
      ssh.listen((s) => s.destroy());
      // A free port for the "closed" case.
      final closedSocket = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final closed = closedSocket.port;
      await closedSocket.close();

      final scanner = NetworkScanner(
        ports: <int>[ssh.port, closed],
        classify: (p) => p == ssh.port ? Protocol.ssh : Protocol.vnc,
      );
      var changes = 0;
      await scanner.sweep(<String>['127.0.0.1'], onChange: () => changes++);
      expect(scanner.found, hasLength(1));
      expect(scanner.found.single.services, <FoundService>{
        FoundService(Protocol.ssh, ssh.port),
      });
      expect(changes, 1);
    });
  });

  group('tailscale', () {
    test('status --json lists peers with their IPv4 address', () {
      const json = '''
{
  "Self": {"HostName": "this-one", "TailscaleIPs": ["100.64.0.1"], "OS": "linux", "Online": true},
  "Peer": {
    "nodekey:a": {"HostName": "desk", "DNSName": "desk.tail1234.ts.net.", "TailscaleIPs": ["100.101.1.2", "fd7a:115c::2"], "OS": "windows", "Online": true},
    "nodekey:b": {"HostName": "Mini", "TailscaleIPs": ["fd7a:115c::3", "100.101.1.3"], "OS": "linux", "Online": false}
  }
}''';
      final devices = parseTailscaleStatus(json);
      expect(devices.map((d) => d.name), <String>['desk', 'Mini']);
      expect(devices.first.address, '100.101.1.2');
      expect(devices.first.likelyProtocol, Protocol.rdp);
      expect(devices.last.address, '100.101.1.3');
      expect(devices.last.online, isFalse);
    });

    test('the API device list parses the same way', () {
      const json = '''
{"devices": [
  {"hostname": "macbook", "name": "macbook.tail1234.ts.net", "addresses": ["100.70.0.9", "fd7a::9"], "os": "macOS", "connectedToControl": true},
  {"name": "phone.tail1234.ts.net", "addresses": ["100.70.0.8"], "os": "android"}
]}''';
      final devices = parseTailscaleApiDevices(json);
      expect(devices.map((d) => d.name), <String>['macbook', 'phone']);
      expect(devices.first.likelyProtocol, Protocol.vnc);
      expect(devices.last.likelyProtocol, Protocol.ssh);
    });

    test('an expired token is explained', () async {
      final client = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer tskey-api-x');
        return http.Response('unauthorized', 401);
      });
      await expectLater(
        tailnetFromApi('tskey-api-x', client: client),
        throwsA(
          isA<TailscaleApiException>().having(
            (e) => e.message,
            'message',
            contains('90 days'),
          ),
        ),
      );
    });
  });
}
