import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/wake/mac_lookup.dart';
import 'package:periscope/features/wake/wake_sender.dart';

void main() {
  test('reads a complete Linux ARP entry and skips incomplete ones', () {
    const table = '''
IP address       HW type     Flags       HW address            Mask     Device
198.51.100.159       0x1         0x0         00:00:00:00:00:00     *        enp37s0
198.51.100.2         0x1         0x2         04:42:1a:90:61:40     *        enp37s0
''';
    expect(parseLinuxArp(table, '198.51.100.2'), '04:42:1a:90:61:40');
    expect(parseLinuxArp(table, '198.51.100.159'), isNull);
    expect(parseLinuxArp(table, '198.51.100.3'), isNull);
  });

  test('reads Windows and macOS arp output', () {
    const windows = '''
Interface: 198.51.100.50 --- 0x5
  Internet Address      Physical Address      Type
  198.51.100.159            2c-f0-5d-0e-37-16     dynamic
''';
    const mac = '? (198.51.100.159) at 2c:f0:5d:e:37:16 on en0 ifscope [ethernet]';
    expect(parseArpOutput(windows, '198.51.100.159'), '00:00:5e:00:53:11');
    expect(parseArpOutput(mac, '198.51.100.159'), '00:00:5e:00:53:11');
    expect(
      parseArpOutput('? (198.51.100.9) at (incomplete) on en0', '198.51.100.9'),
      isNull,
    );
  });

  test('the SSH command prints a MAC on Linux', () async {
    final out = await Process.run('sh', <String>['-c', macCommand]);
    expect(
      '${out.stdout}'.trim(),
      matches(RegExp(r'^([0-9a-f]{2}:){5}[0-9a-f]{2}$')),
    );
  }, skip: !Platform.isLinux);

  test('the relay command runs, and exits 127 with no wake tool', () async {
    final out = await Process.run(
      '/bin/sh',
      <String>['-c', relayWakeCommand('02:00:00:00:00:01')],
      environment: <String, String>{'PATH': '/nonexistent'},
      includeParentEnvironment: false,
    );
    expect(out.exitCode, 127);
    expect('${out.stderr}', contains('no wake tool'));
  }, skip: !Platform.isLinux);
}
