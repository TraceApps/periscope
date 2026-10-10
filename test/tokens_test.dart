// The app, the web console and the browser viewer take their colors, radii,
// motion and type from one file (design/tokens.json). This fails when a
// generated file is out of date or a color pair misses its contrast minimum.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/tokens.dart';

void main() {
  test('the generated tokens are up to date and every color pair reads', () {
    final r = Process.runSync('python3', <String>['tool/tokens.py', '--check']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });

  test('the web console\'s shared words are the app\'s, up to date', () {
    final r = Process.runSync('python3', <String>[
      'tool/strings.py',
      '--check',
    ]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });

  test('the generated icons are up to date', () {
    final r = Process.runSync('python3', <String>['tool/icons.py', '--check']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });

  test('any accent someone picks reads, in both themes', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (la > lb ? la + 0.05 : lb + 0.05) /
          (la > lb ? lb + 0.05 : la + 0.05);
    }

    // As tool/tokens.py sweeps them: every 30 degrees, vivid and soft, deep
    // to pale, and the greys.
    final picks = <Color>[
      for (var h = 0; h < 360; h += 30)
        for (final s in <double>[1, 0.5])
          for (final l in <double>[0.2, 0.4, 0.5, 0.6, 0.75, 0.9])
            HSLColor.fromAHSL(1, h.toDouble(), s, l).toColor(),
      const Color(0xFF000000),
      const Color(0xFF808080),
      const Color(0xFFFFFFFF),
      const Color(0xFF66FF66),
      const Color(0xFFFFE066),
    ];
    for (final base in <PsColors>[PsColors.dark, PsColors.light]) {
      final dark = identical(base, PsColors.dark);
      for (final pick in picks) {
        final c = base.withAccent(pick, dark: dark);
        final name = '${dark ? 'dark' : 'light'} $pick';
        for (final bg in <Color>[c.canvas, c.surface, c.surfaceHigh]) {
          expect(
            contrast(c.accent, bg),
            greaterThanOrEqualTo(4.5),
            reason: name,
          );
        }
        expect(
          contrast(c.accent, c.accentMuted),
          greaterThanOrEqualTo(4.5),
          reason: name,
        );
        expect(
          contrast(c.onAccent, c.accentFill),
          greaterThanOrEqualTo(4.5),
          reason: name,
        );
      }
    }
  });
}
