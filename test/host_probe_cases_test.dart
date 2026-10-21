// What a machine runs and its MAC, read from what the probes print: the
// cases in design/host-probe.json, which the server's host_probe.rs runs
// too, so the app and the web learn the same thing over SSH.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/model/host_os.dart';
import 'package:periscope/features/terminal/terminal_folder.dart';
import 'package:periscope/features/wake/mac_lookup.dart';

void main() {
  final doc = jsonDecode(File('design/host-probe.json').readAsStringSync()) as Map<String, Object?>;
  final commands = (doc['commands']! as Map).cast<String, String>();

  test('the commands are the server\'s', () {
    expect(osProbeCommand, commands['os']);
    expect(macCommand, commands['mac']);
    expect(shellFolderCommand, commands['folder']);
  });

  for (final c in (doc['cases']! as List).cast<Map<String, Object?>>()) {
    test(c['name']! as String, () {
      final input = c['input']! as String;
      final expected = c['expect'];
      switch (c['kind']) {
        case 'mac':
          final mac = normalizeMac(input.trim());
          expect(mac == '00:00:00:00:00:00' ? null : mac, expected);
        default:
          final os = c['kind'] == 'windows' ? parseWindowsVer(input) : parseOsProbe(input);
          if (expected == null) {
            expect(os, isNull);
            return;
          }
          final json = os!.toJson();
          (expected as Map).forEach((k, v) => expect(json[k], v, reason: '$k'));
      }
    });
  }
}
