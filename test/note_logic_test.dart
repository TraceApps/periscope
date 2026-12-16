// Leave a Note on every side: the same cases as the web console's and the
// browser viewer's (design/note-cases.json, web/tests/notes.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/notes/note_logic.dart';

void main() {
  final cases =
      jsonDecode(File('design/note-cases.json').readAsStringSync())
          as Map<String, Object?>;
  final arb =
      jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync())
          as Map<String, Object?>;
  List<List<Object?>> rows(String key) =>
      (cases[key]! as List).cast<List<Object?>>();
  // "@@N" stands for N letters x.
  String text(String s) => s.replaceAllMapped(
    RegExp(r'@@(\d+)'),
    (m) => 'x' * int.parse(m[1]!),
  );

  test('the cap is the same everywhere', () {
    expect(noteMost, cases['most']);
  });

  test("More's Leave a Note row", () {
    for (final c in rows('menu')) {
      final i = c[0]! as Map<String, Object?>;
      final got = noteMenu(
        agent: i['agent']! as bool,
        phone: i['phone']! as bool,
        guest: i['guest']! as bool,
        notes: i['notes'] as bool?,
      );
      expect(<String, Object?>{
        'show': got.show,
        'enabled': got.enabled,
        'why': got.why,
      }, c[1], reason: jsonEncode(i));
    }
  });

  test('what may be left', () {
    for (final c in rows('check')) {
      expect(noteCheck(text(c[0]! as String)), c[1], reason: '${c[0]}');
    }
  });

  test("how each note's doing", () {
    for (final c in rows('state')) {
      expect(
        noteState((c[0]! as Map).cast<String, Object?>()),
        c[1],
        reason: jsonEncode(c[0]),
      );
    }
  });

  test("what the computer's page says of its agent, in the app's words", () {
    for (final c in rows('gap')) {
      final key = noteGapKey(c[0] as String?);
      expect(key, c[1], reason: '${c[0]}');
      if (key != null) expect(arb[key], isNotNull, reason: key);
    }
  });
}
