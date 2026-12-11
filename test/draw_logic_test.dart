// Draw's shared rules: the same cases as the web console's, the browser
// viewer's and the agent's (design/draw-cases.json, web/tests/draw.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/draw/draw_logic.dart';

void main() {
  final cases = jsonDecode(File('design/draw-cases.json').readAsStringSync()) as Map<String, Object?>;
  List<List<Object?>> rows(String key) => (cases[key]! as List).cast<List<Object?>>();

  DrawBoard board(List<Object?> steps) {
    final b = DrawBoard();
    for (final s in steps.cast<List<Object?>>()) {
      b.apply((s[2]! as Map).cast<String, Object?>(), s[1]! as String, s[0]! as int);
    }
    return b;
  }

  test('points are whole numbers from 0 to 10000', () {
    for (final c in rows('quantize')) {
      expect(quantize((c[0]! as num).toDouble()), c[1], reason: '$c');
    }
  });

  test('each person has their own color', () {
    for (final c in rows('color')) {
      expect(colorFor(c[0]! as String), c[1], reason: '$c');
    }
  });

  test('a stroke is sent in batches, an arrow or box whole', () {
    for (final c in rows('batches')) {
      final st = StrokeOut(7, DrawTool.byName(c[0])!, '#e2b451');
      final got = <Object?>[];
      for (final s in c[1]! as List) {
        if (s == 'end') {
          st.end();
        } else if (s == 'take') {
          got.add(st.take());
        } else {
          final p = (s as List).cast<num>();
          st.add(p[0].toDouble(), p[1].toDouble());
        }
      }
      expect(jsonEncode(got), jsonEncode(c[2]), reason: '$c');
    }
  });

  test('strokes fade 4 s after they end, unless kept; undo and clear', () {
    for (final c in rows('board')) {
      final b = board(c[0]! as List);
      final now = c[1]! as int;
      b.prune(now);
      expect(
        jsonEncode([for (final s in b.strokes) [s.from, s.id, (b.alpha(s, now) * 100).round()]]),
        jsonEncode(c[2]),
        reason: '$c',
      );
    }
  });

  test("a laser's trail fades in under a second", () {
    for (final c in rows('laser')) {
      final s = Stroke('me', 1, DrawTool.laser, '#e2b451', 60)
        ..points = [for (final t in (c[0]! as List).cast<int>()) (0, 0, t)]
        ..end = c[1] as int?;
      final now = c[2]! as int;
      expect([for (var i = 0; i < s.points.length; i++) (pointAlpha(s, i, now) * 100).round()], c[3], reason: '$c');
    }
  });

  test('when the board next changes by itself', () {
    for (final c in rows('next')) {
      expect(board(c[0]! as List).nextChange(c[1]! as int), c[2], reason: '$c');
    }
  });

  test("an arrow's head points back along it", () {
    final h = arrowHead(0, 0, 100, 0, 4);
    expect((h[0].$1, h[0].$2), (100.0, 0.0));
    expect(h[0].$3 < 100 && h[1].$3 < 100 && h[0].$4 * h[1].$4 < 0, isTrue);
  });
}
