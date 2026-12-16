// Run Command's words: the same cases as the web console's
// (design/run-command-cases.json, web/tests/run-command.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/run_command.dart';

void main() {
  final cases =
      jsonDecode(File('design/run-command-cases.json').readAsStringSync())
          as Map<String, Object?>;
  List<List<Object?>> rows(String key) =>
      (cases[key]! as List).cast<List<Object?>>();

  test('each state: its label, tone and why', () {
    for (final c in rows('states')) {
      final state = c[0]! as String;
      final (key, count) = runStateLabel(state, c[1] as int?);
      expect(<Object?>[key, count], c[2], reason: state);
      expect(runTone(state).name, c[3], reason: state);
      expect(runWhy(state), c[4], reason: state);
    }
  });

  test('whether it ran, so it may have printed something', () {
    for (final c in rows('ran')) {
      expect(runRan(c[0]! as String), c[1], reason: '${c[0]}');
    }
  });

  test('the summary, in its order', () {
    for (final c in rows('summary')) {
      expect(
        runSummary((c[0]! as List).cast<String>())
            .map((e) => <Object>[e.$1, e.$2])
            .toList(),
        c[1],
        reason: '$c',
      );
    }
    expect(runGoing(<String>['done', 'running']), isTrue);
    expect(runGoing(<String>['done']), isFalse);
  });

  test('a run is named by its first line', () {
    for (final c in rows('first_line')) {
      expect(runFirstLine(c[0]! as String), c[1], reason: '$c');
    }
  });

  test('the time limits', () {
    expect(runTimeouts, rows('timeouts').map((c) => c[0]).toList());
    expect(runTimeoutDefault, 60);
    for (final c in rows('timeouts')) {
      final (key, count) = runTimeoutLabel(c[0]! as int);
      expect(<Object>[key, count], c[1], reason: '$c');
    }
  });

  test('offered, and asked first for more than one', () {
    for (final c in rows('may')) {
      expect(runMay(c[0]).name, c[1], reason: '$c');
    }
    for (final c in rows('confirm')) {
      expect(runConfirm(c[0]! as int), c[1], reason: '$c');
    }
  });
}
