import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/input/pen_logic.dart';

/// Pen Pressure, against the cases the browser viewer's `<pen-logic>` and the
/// agent read too (design/pen-cases.json, web/tests/pen.test.mjs,
/// periscope-stream's wire.rs).
void main() {
  final cases =
      jsonDecode(File('design/pen-cases.json').readAsStringSync())
          as Map<String, dynamic>;
  PenSample sample(Object? j) =>
      PenSample.fromJson((j as Map).cast<String, dynamic>());

  test('the most of a stroke a frame sends is the same everywhere', () {
    expect(penMost, cases['most']);
  });

  test("a sample's line", () {
    for (final c in cases['line'] as List) {
      expect(penLine(sample(c[0])), c[1], reason: jsonEncode(c[0]));
    }
  });

  test("a frame's samples, thinned", () {
    for (final c in cases['batch'] as List) {
      final samples = (c[0] as List).map(sample).toList();
      expect(penBatch(samples, most: c[1] as int), c[2], reason: jsonEncode(c[0]));
    }
  });

  test("More's Pen Pressure row", () {
    for (final c in cases['menu'] as List) {
      final i = (c[0] as Map).cast<String, dynamic>();
      final w = (c[1] as Map).cast<String, dynamic>();
      expect(
        penMenu(
          agent: i['agent'] as bool,
          phone: i['phone'] as bool? ?? false,
          seen: i['seen'] as bool,
          pen: i['pen'] as bool?,
          why: i['why'] as String?,
        ),
        PenMenu(w['show'] as bool, w['enabled'] as bool, w['why'] as String?),
        reason: jsonEncode(i),
      );
    }
  });

  test('either end of a pen goes as a pen; the mouse and a finger never', () {
    expect(penKind(PointerDeviceKind.stylus), isTrue);
    expect(penKind(PointerDeviceKind.invertedStylus), isTrue);
    expect(eraserKind(PointerDeviceKind.invertedStylus), isTrue);
    for (final k in [PointerDeviceKind.mouse, PointerDeviceKind.touch, PointerDeviceKind.trackpad, PointerDeviceKind.unknown]) {
      expect(penKind(k), isFalse);
      expect(eraserKind(k), isFalse);
    }
    expect(eraserKind(PointerDeviceKind.stylus), isFalse);
  });

  test("a Flutter stylus as a sample", () {
    for (final c in cases['flutter'] as List) {
      final p = (c[0] as Map).cast<String, dynamic>();
      final want = (c[1] as Map).cast<String, dynamic>();
      final got = penFromPointer(
        x: 0.5,
        y: 0.5,
        inverted: p['inverted'] as bool,
        down: p['down'] as bool,
        buttons: p['buttons'] as int,
        pressure: (p['pressure'] as num).toDouble(),
        pressureMin: (p['pressureMin'] as num).toDouble(),
        pressureMax: (p['pressureMax'] as num).toDouble(),
        tilt: (p['tilt'] as num).toDouble(),
        orientation: (p['orientation'] as num).toDouble(),
      ).toJson();
      for (final k in want.keys) {
        final w = want[k];
        if (w is num) {
          expect((got[k]! as num).toDouble(), closeTo(w.toDouble(), 0.001), reason: '$k for ${jsonEncode(p)}');
        } else {
          expect(got[k], w, reason: '$k for ${jsonEncode(p)}');
        }
      }
    }
  });
}
