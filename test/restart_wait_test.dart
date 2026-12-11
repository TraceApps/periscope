// Restart and Reconnect on every side: the same cases as the web console's
// and the browser viewer's (design/restart-cases.json,
// web/tests/restart.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/power/restart_wait.dart';

void main() {
  final cases =
      jsonDecode(File('design/restart-cases.json').readAsStringSync())
          as Map<String, Object?>;
  List<List<Object?>> rows(String key) =>
      (cases[key]! as List).cast<List<Object?>>();

  test('the three steps for each phase', () {
    for (final c in rows('steps')) {
      final phase = c[0]! as String;
      expect(
        restartSteps(phase.isEmpty ? null : phase).map((s) => s.name).toList(),
        c[1],
        reason: '$c',
      );
    }
  });

  test('the clock: minutes and two-digit seconds', () {
    for (final c in rows('clock')) {
      expect(restartClock(c[0]! as int), c[1], reason: '$c');
    }
  });

  test("counted on from the server's word, never back", () {
    for (final c in rows('elapsed')) {
      expect(
        restartElapsed(c[0]! as int, c[1]! as int, c[2]! as int),
        c[3],
        reason: '$c',
      );
    }
  });

  test("Power's tiles through the agent, Safe Mode where it can", () {
    for (final c in rows('tiles')) {
      final d = (c[0]! as Map).cast<String, Object?>();
      expect(
        agentPowerTiles(
          online: d['online'] == true,
          power: d['power'] == true,
          runsAs: d['runs_as'] as String?,
          safeBoot: d['safe_boot'] == true,
          safeMode: d['safe_mode'] == true,
        ),
        c[1],
        reason: '$c',
      );
    }
  });

  test('waiting is only while it shuts down or starts', () {
    expect(restartWaiting(null), isFalse);
    expect(restartWaiting(<String, Object?>{'phase': 'shutting_down'}), isTrue);
    expect(restartWaiting(<String, Object?>{'phase': 'starting'}), isTrue);
    expect(restartWaiting(<String, Object?>{'phase': 'back'}), isFalse);
    expect(restartWaiting(<String, Object?>{'phase': 'late'}), isFalse);
  });
}
