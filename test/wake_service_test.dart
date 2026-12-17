import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/wake/wake_service.dart';

void main() {
  group('magic packet', () {
    test('is 102 bytes: 6 sync bytes then the MAC 16 times', () {
      final p = WakeService.buildMagicPacket('00:00:5e:00:53:01');
      expect(p.length, 102);
      expect(p.sublist(0, 6), everyElement(0xFF));

      const mac = <int>[0x00, 0x00, 0x5e, 0x00, 0x53, 0x01];
      for (var rep = 0; rep < 16; rep++) {
        expect(
          p.sublist(6 + rep * 6, 6 + rep * 6 + 6),
          mac,
          reason: 'repetition $rep',
        );
      }
    });

    test('accepts the separators people actually type', () {
      final canonical = WakeService.buildMagicPacket('00:00:5e:00:53:01');
      for (final form in <String>[
        '00:00:5E:00:53:01',
        '00-00-5e-00-53-01',
        '0000.5e00.5301',
        '00005e005301',
      ]) {
        expect(WakeService.buildMagicPacket(form), canonical, reason: form);
      }
    });

    test('rejects anything that is not twelve hex digits', () {
      expect(
        () => WakeService.buildMagicPacket('00:00:5e:00:53'),
        throwsArgumentError,
      );
      expect(
        () => WakeService.buildMagicPacket('zz:00:5e:00:53:01'),
        throwsArgumentError,
      );
    });
  });

  group('subnet broadcast', () {
    test('derives the /24 broadcast address', () {
      expect(WakeService.subnetBroadcastFor('192.168.40.10'), '192.168.40.255');
      expect(WakeService.subnetBroadcastFor('192.168.1.5'), '192.168.1.255');
    });

    test('returns null for hostnames and malformed input', () {
      expect(WakeService.subnetBroadcastFor('desktop.local'), isNull);
      expect(WakeService.subnetBroadcastFor('10.0.2'), isNull);
      expect(WakeService.subnetBroadcastFor('192.168.40.999'), isNull);
    });
  });

  group('mac normalization', () {
    test('canonicalises to lowercase colon form', () {
      expect(normalizeMac('00-00-5E-00-53-01'), '00:00:5e:00:53:01');
      expect(normalizeMac('00005e005301'), '00:00:5e:00:53:01');
    });

    test('returns null when it is not a MAC', () {
      expect(normalizeMac('nope'), isNull);
      expect(normalizeMac('00:00:5e:00:53'), isNull);
    });
  });

  group('host endpoint', () {
    const base = Host(
      id: 'x',
      label: 'Desk',
      address: '192.168.40.10',
      protocol: Protocol.rdp,
      port: 3389,
    );

    test('hides the port when it is the protocol default', () {
      expect(base.endpoint, '192.168.40.10');
    });

    test(
      'shows the port when it is not, because that is what gets forgotten',
      () {
        expect(base.copyWith(port: 13391).endpoint, '192.168.40.10:13391');
      },
    );
  });
}
