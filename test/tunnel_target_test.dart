// A forward's target host: just a name or address. A whole address passed
// the old not-empty check and then every connection through it failed.
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/tunnels/tunnels_screen.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  String? p(String v) => tunnelTargetProblem(v, l);

  test('names and addresses pass', () {
    for (final ok in <String>[
      'localhost',
      'db.internal',
      '192.0.2.10',
      'fe80::1',
      '[fe80::1]',
      '2001:db8::5',
    ]) {
      expect(p(ok), isNull, reason: ok);
    }
  });

  test('a scheme, a path, a port or a space is refused, saying why', () {
    expect(p(''), l.editorRequired);
    expect(p('http://web'), l.tunnelsTargetNoScheme);
    expect(p('web/admin'), l.tunnelsTargetNoScheme);
    expect(p('db:5432'), l.tunnelsTargetNoPort);
    expect(p('[fe80::1]:22'), l.tunnelsTargetNoPort);
    expect(p('my host'), l.tunnelsTargetNoSpaces);
  });
}
