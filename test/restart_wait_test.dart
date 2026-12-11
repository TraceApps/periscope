// Restart and Reconnect on every side: the same cases as the web console's
// and the browser viewer's (design/restart-cases.json,
// web/tests/restart.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:periscope/features/power/power.dart';
import 'package:periscope/features/power/power_sheet.dart';
import 'package:periscope/features/power/restart_wait.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:periscope/features/session/remote_session_screen.dart';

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

  test("a tile's action and title: Restart Normally sends restart", () {
    final l = lookupAppLocalizations(const Locale('en'));
    expect(tileAction('restart_normally'), PowerAction.restart);
    expect(powerWord(tileAction('restart_normally')), 'restart');
    expect(powerWord(tileAction('restart_safe')), 'restart_safe');
    expect(powerWord(tileAction('sleep')), 'sleep');
    expect(powerWord(tileAction('shutdown')), 'shutdown');
    expect(
      powerTileTitle(PowerAction.restart, l, normally: true),
      l.powerRestartNormally,
    );
    expect(l.powerRestartNormally, 'Restart Normally');
    expect(powerTileTitle(PowerAction.restart, l), l.powerRestart);
    // Every case's tiles map to the action each sends.
    for (final c in rows('tiles')) {
      for (final tile in (c[1]! as List).cast<String>()) {
        expect(
          powerWord(tileAction(tile)),
          tile == 'restart_normally' ? 'restart' : tile,
          reason: tile,
        );
      }
    }
  });

  test('let go of by the server: back if online, late if not', () {
    for (final c in rows('phase_now')) {
      expect(
        restartPhaseNow(
          (c[0] as Map?)?.cast<String, Object?>(),
          online: c[1]! as bool,
        ),
        c[2],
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

  test('a definite end ends the wait; a failed try keeps waiting', () {
    // The agent's own ends (periscope_stream): turned away, In Use, this
    // device's other session, nobody answered, replaced, no screen; and an
    // end on purpose.
    for (final reason in <String>[
      "The computer didn't let this device in",
      'someone else is connected: Sam',
      'this computer is open in another session here',
      'nobody answered in time',
      'another device connected to the computer',
      "the computer couldn't share its screen: no monitor",
      'the computer ended the session',
    ]) {
      expect(sessionEndFinal(reason), isTrue, reason: reason);
    }
    // Still starting: refused, timed out, dropped. Tried again.
    for (final reason in <String?>[
      null,
      'Connection refused (os error 111)',
      'timed out',
      'connection reset',
    ]) {
      expect(sessionEndFinal(reason), isFalse, reason: '$reason');
    }
    expect(sessionErrorFinal('certificate not trusted'), isTrue);
    expect(sessionErrorFinal('Connection refused (os error 111)'), isFalse);
    // The session ends the wait on each, before its own page is set.
    final src = File(
      'lib/features/session/remote_session_screen.dart',
    ).readAsStringSync();
    expect(src, contains('if (sessionEndFinal(reason)) _endRestart();'));
    expect(
      src,
      contains(
        'if (!sessionErrorFinal(message) && _maybeReconnect(message)) return;\n'
        '        // Final: a restart\'s wait is over too, so its page shows.\n'
        '        _endRestart();',
      ),
    );
  });
}
