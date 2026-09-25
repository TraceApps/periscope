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
      <String>['-c', relayWakeCommand('02:00:00:00:00:01', extraPath: '')],
      environment: <String, String>{'PATH': '/nonexistent'},
      includeParentEnvironment: false,
    );
    expect(out.exitCode, 127);
    expect('${out.stderr}', contains('no wake tool'));
  }, skip: !Platform.isLinux);

  // As on an ASUS router: only ether-wake, only in a folder the command's
  // search path lacks until the command adds it. No command -v needed.
  test('the relay command finds ether-wake off the default path', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-wake-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final log = File('${dir.path}/called');
    File('${dir.path}/ether-wake')
      ..writeAsStringSync(
        '#!/bin/sh\necho "\$@" >> ${log.path}\n[ "\$2" = br0 ]\n',
      )
      ..setLastModifiedSync(DateTime.now());
    await Process.run('chmod', <String>['+x', '${dir.path}/ether-wake']);
    final out = await Process.run(
      '/bin/sh',
      <String>[
        '-c',
        relayWakeCommand('02:00:00:00:00:01', extraPath: dir.path),
      ],
      environment: <String, String>{'PATH': '/usr/bin:/bin'},
      includeParentEnvironment: false,
    );
    expect(out.exitCode, 0, reason: '${out.stderr}');
    expect(log.readAsStringSync(), contains('-i br0 02:00:00:00:00:01'));
  }, skip: !Platform.isLinux);

  test('a wake tool that runs but fails is not "no tool"', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-wake-');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/ether-wake').writeAsStringSync('#!/bin/sh\nexit 1\n');
    await Process.run('chmod', <String>['+x', '${dir.path}/ether-wake']);
    final out = await Process.run(
      '/bin/sh',
      <String>[
        '-c',
        relayWakeCommand('02:00:00:00:00:01', extraPath: dir.path),
      ],
      environment: <String, String>{'PATH': '/nonexistent'},
      includeParentEnvironment: false,
    );
    expect(out.exitCode, 1);
    expect('${out.stderr}', contains('ran but failed'));
  }, skip: !Platform.isLinux);
}
