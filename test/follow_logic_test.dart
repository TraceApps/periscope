// Follow Remote Cursor and Follow Remote Window Focus: the same cases as
// the browser viewer's (design/follow-cases.json, web/tests/follow.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/follow_logic.dart';

void main() {
  final cases = jsonDecode(
    File('design/follow-cases.json').readAsStringSync(),
  ) as Map<String, Object?>;

  test('the timings are the shared ones', () {
    expect(followSettleMs, cases['settle']);
    expect(followPauseMs, cases['pause']);
  });

  test("the agent's F line", () {
    for (final c in (cases['parse']! as List).cast<List<Object?>>()) {
      final got = followParse(c[0]! as String);
      expect(
        got == null ? null : <int?>[got.cursor, got.focus],
        c[1],
        reason: c[0] as String?,
      );
    }
  });

  test('the screens there are, and when the Follow rows show', () {
    for (final c in (cases['screens']! as List).cast<List<Object?>>()) {
      final screens = followScreens(c[0]! as int, virtual: c[1]! as bool);
      expect(screens, c[2], reason: '$c');
      expect(followRowsShown(screens), c[3], reason: '$c');
    }
  });

  for (final run in (cases['runs']! as List).cast<Map<String, Object?>>()) {
    test(run['name']! as String, () {
      final base = (run['options']! as Map).cast<String, Object?>();
      final f = FollowLogic();
      FollowOptions options(Object? over) {
        final o = <String, Object?>{
          ...base,
          ...(over! as Map).cast<String, Object?>(),
        };
        return FollowOptions(
          cursor: o['cursor']! as bool,
          focus: o['focus']! as bool,
          shown: o['shown']! as int,
          screens: o['screens']! as int,
          mayPick: o['mayPick']! as bool,
        );
      }

      for (final step in (run['steps']! as List).cast<List<Object?>>()) {
        final at = step[1]! as int;
        switch (step[0]) {
          case 'report':
            f.report(at, step[2] as int?, step[3] as int?);
          case 'pick':
            f.picked(at);
          case 'move':
            f.moved();
          case 'decide':
            expect(f.decide(at, options(step[2])), step[3], reason: '$step');
          case 'due':
            expect(f.due(at, options(step[2])), step[3], reason: '$step');
        }
      }
    });
  }
}
