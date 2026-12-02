// What a machine runs and its MAC, read from what the probes print: the
// cases in design/host-probe.json, which the server's host_probe.rs runs
// too, so the app and the web learn the same thing over SSH.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/model/host_os.dart';
import 'package:periscope/features/hosts/model/same_machine.dart';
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

  group('which saved hosts are the same machine', () {
    for (final c in (doc['same_machine']! as List).cast<Map<String, Object?>>()) {
      test(c['name']! as String, () {
        final specs = (c['hosts']! as List).cast<Map<String, Object?>>();
        final hosts = <Host>[
          for (final h in specs)
            Host(
              id: h['id']! as String,
              label: h['id']! as String,
              address: h['address']! as String,
              protocol: Protocol.values.byName(h['protocol']! as String),
              port: h['port']! as int,
              jumpHostId: h['jump'] as String?,
            ),
        ];
        final keys = <String, String?>{for (final h in specs) h['id']! as String: h['key'] as String?};
        final learner = hosts.firstWhere((h) => h.id == c['learner']);
        final got = [
          for (final h in hosts)
            if (sameMachine(hosts, learner, h, key: (h) => keys[h.id])) h.id,
        ]..sort();
        expect(got, (c['expect']! as List).cast<String>());
      });
    }
  });

  group('which hosts are pinged before their port is knocked on', () {
    for (final c in (doc['pings_first']! as List).cast<Map<String, Object?>>()) {
      test(c['name']! as String, () {
        final os = c['os'] as String?;
        final host = Host(
          id: 'h',
          label: 'h',
          address: '192.0.2.1',
          protocol: Protocol.values.byName(c['protocol']! as String),
          port: 1,
          os: os == null ? null : HostOs(id: os, name: os, source: OsSource.hint, checked: DateTime(2026)),
        );
        expect(ReachabilityProbe.pingsFirst(host), c['expect']);
      });
    }
  });

  group('what a minute\'s recheck does instead of knocking (reach.rs runs these too)', () {
    for (final c in (doc['rechecks']! as List).cast<Map<String, Object?>>()) {
      test(c['name']! as String, () {
        expect(
          ReachabilityProbe.recheckStep(
            pingsFirst: c['pings_first']! as bool,
            ping: c['ping'] as bool?,
            answersPing: c['answers_ping']! as bool,
            last: c['last'] as bool?,
          ).name,
          c['expect'],
        );
      });
    }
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
