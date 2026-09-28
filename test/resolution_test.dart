import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';

void main() {
  test('parses and prints the stored form', () {
    final r = Resolution.tryParse('1920x1080');
    expect(r, const Resolution(1920, 1080));
    expect(r.toString(), '1920x1080');
    expect(r!.label, '1920 × 1080');
  });

  test('rejects anything else', () {
    for (final bad in <String?>[
      null,
      '',
      'auto',
      '1920',
      '1920x',
      'x1080',
      '19200x1080',
    ]) {
      expect(Resolution.tryParse(bad), isNull, reason: '$bad');
    }
  });

  test(
    'a host keeps its resolution through JSON, and defaults to automatic',
    () {
      const host = Host(
        id: 'a',
        label: 'Desk',
        address: '198.51.100.159',
        protocol: Protocol.rdp,
        port: 3389,
        resolution: Resolution(2560, 1440),
      );
      final back = Host.fromJson(host.toJson());
      expect(back.resolution, const Resolution(2560, 1440));

      final json = host.toJson()..remove('resolution');
      expect(Host.fromJson(json).resolution, isNull);
      expect(host.copyWith(clearResolution: true).resolution, isNull);

      // VNC's "the server's own size" survives too.
      final server = host.copyWith(resolution: Resolution.server);
      expect(server.toJson()['resolution'], 'server');
      expect(Host.fromJson(server.toJson()).resolution, Resolution.server);
    },
  );
}
