import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/sso.dart';
import 'package:periscope/l10n/l10n.dart';

/// The same cases as the web console's (design/sso-cases.json,
/// web/tests/sso.test.mjs): a single sign-on provider reads the same in both.
void main() {
  final cases =
      jsonDecode(File('design/sso-cases.json').readAsStringSync()) as Map;
  final l = lookupAppLocalizations(const Locale('en'));

  test('the Provider choices and their example addresses', () {
    expect(
      <List<String>>[
        for (final (name, example) in ssoPresets) <String>[name, example],
      ],
      cases['presets'],
    );
    for (final p in (cases['presets'] as List).cast<List>()) {
      expect(ssoPresetExample(p[0] as String), p[1]);
    }
    expect(ssoPresetExample(''), 'https://');
  });

  test('choosing one names the button after it, until the name is changed',
      () {
    for (final c in (cases['pick'] as List).cast<Map>()) {
      expect(
        ssoNameAfterPick(c['name'] as String, c['preset'] as String),
        c['expect'],
        reason: '$c',
      );
    }
  });

  test('a provider row sums it up', () {
    for (final c in (cases['summary'] as List).cast<Map>()) {
      expect(
        ssoSummary(l, (c['provider'] as Map).cast<String, Object?>()),
        c['expect'],
        reason: '$c',
      );
    }
  });
}
