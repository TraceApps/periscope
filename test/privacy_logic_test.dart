// Privacy Mode on every side: the same cases as the web console's and the
// browser viewer's (design/privacy-cases.json, web/tests/privacy.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/privacy_logic.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  final cases =
      jsonDecode(File('design/privacy-cases.json').readAsStringSync())
          as Map<String, Object?>;
  final arb =
      jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync())
          as Map<String, Object?>;
  List<List<Object?>> rows(String key) =>
      (cases[key]! as List).cast<List<Object?>>();

  test("More's Privacy Mode row", () {
    for (final c in rows('menu')) {
      final i = c[0]! as Map<String, Object?>;
      final about = i['about']! as Map<String, Object?>;
      final want = c[1]! as Map<String, Object?>;
      final got = privacyMenu(
        agent: i['agent']! as bool,
        phone: i['phone']! as bool,
        viewOnly: i['viewOnly']! as bool,
        on: i['on']! as bool,
        privacy: about['privacy'] as bool? ?? false,
        privacyWhy: about['privacy_why'] as String?,
        blockInput: about['block_input'] as bool? ?? false,
        osId: about['id'] as String?,
      );
      expect(<String, Object?>{
        'show': got.show,
        'enabled': got.enabled,
        'checked': got.checked,
        'why': got.why,
      }, want, reason: '$c');
    }
  });

  test('why not, as words', () {
    for (final c in rows('why')) {
      expect(privacyWhyKey(c[0]! as String), c[1], reason: '$c');
    }
  });

  test('the notice for each answer', () {
    for (final c in rows('notice')) {
      expect(
        privacyNoticeKey(c[0]! as String, c[1] as String?, c[2]! as bool),
        c[3],
        reason: '$c',
      );
    }
  });

  test("each key's words are the ARB's", () {
    final l = lookupAppLocalizations(const Locale('en'));
    final keys = <String>{
      for (final c in rows('why')) c[1]! as String,
      for (final c in rows('notice'))
        if (c[3] != null) c[3]! as String,
    };
    for (final k in keys) {
      expect(
        privacyText(l, k, 'DESK'),
        (arb[k]! as String).replaceAll('{host}', 'DESK'),
        reason: k,
      );
    }
  });
}
