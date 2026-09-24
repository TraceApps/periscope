import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/wake/wake_service.dart';

void main() {
  group('magic packet', () {
    test('is 102 bytes: 6 sync bytes then the MAC 16 times', () {
      final p = WakeService.buildMagicPacket('00:00:5e:00:53:11');
      expect(p.length, 102);
      expect(p.sublist(0, 6), everyElement(0xFF));

      const mac = <int>[0x2c, 0xf0, 0x5d, 0x0e, 0x37, 0x16];
      for (var rep = 0; rep < 16; rep++) {
        expect(
          p.sublist(6 + rep * 6, 6 + rep * 6 + 6),
          mac,
          reason: 'repetition $rep',
        );
      }
    });

    test('accepts the separators people actually type', () {
      final canonical = WakeService.buildMagicPacket('00:00:5e:00:53:11');
      for (final form in <String>[
        '00:00:5e:00:53:11',
        '2c-f0-5d-0e-37-16',
        '2cf0.5d0e.3716',
        '2cf05d0e3716',
      ]) {
        expect(WakeService.buildMagicPacket(form), canonical, reason: form);
      }
    });

    test('rejects anything that is not twelve hex digits', () {
      expect(
        () => WakeService.buildMagicPacket('2c:f0:5d:0e:37'),
        throwsArgumentError,
      );
      expect(
        () => WakeService.buildMagicPacket('zz:f0:5d:0e:37:16'),
        throwsArgumentError,
      );
    });
  });

  group('subnet broadcast', () {
    test('derives the /24 broadcast address', () {
      expect(WakeService.subnetBroadcastFor('198.51.100.159'), '198.51.100.255');
      expect(WakeService.subnetBroadcastFor('192.168.1.5'), '192.168.1.255');
    });

    test('returns null for hostnames and malformed input', () {
      expect(WakeService.subnetBroadcastFor('desktop.local'), isNull);
      expect(WakeService.subnetBroadcastFor('10.0.2'), isNull);
      expect(WakeService.subnetBroadcastFor('198.51.100.999'), isNull);
    });
  });

  group('mac normalization', () {
    test('canonicalises to lowercase colon form', () {
      expect(normalizeMac('2C-F0-5D-0E-37-16'), '00:00:5e:00:53:11');
      expect(normalizeMac('2cf05d0e3716'), '00:00:5e:00:53:11');
    });

    test('returns null when it is not a MAC', () {
      expect(normalizeMac('nope'), isNull);
      expect(normalizeMac('2c:f0:5d:0e:37'), isNull);
    });
  });

  group('host endpoint', () {
    const base = Host(
      id: 'x',
      label: 'Desk',
      address: '198.51.100.159',
      protocol: Protocol.rdp,
      port: 3389,
    );

    test('hides the port when it is the protocol default', () {
      expect(base.endpoint, '198.51.100.159');
    });

    test(
      'shows the port when it is not, because that is what gets forgotten',
      () {
        expect(base.copyWith(port: 33892).endpoint, '198.51.100.159:33892');
      },
    );
  });
}
