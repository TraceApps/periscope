// Draw in a session: what's sent ("D" JSON, batched every 33 ms), the board
// drawn here, Undo, Clear and Keep, two fingers dropping a stroke, the
// computer's About, and D and Esc. The browser viewer's tests check the same.
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/draw/draw_input.dart';
import 'package:periscope/features/draw/draw_logic.dart';
import 'package:periscope/features/draw/draw_session.dart';

void main() {
  late List<Map<String, Object?>> sent;
  late int clock;
  DrawSession session({bool inPicture = false}) {
    sent = <Map<String, Object?>>[];
    clock = 1000;
    return DrawSession(send: (j) => sent.add((jsonDecode(j) as Map).cast<String, Object?>()), clock: () => clock)
      ..about(draws: true, inPicture: inPicture)
      ..setOn(true);
  }

  test('offered only when the computer shows strokes; off again when it stops', () {
    final d = DrawSession(send: (_) {});
    d.setOn(true);
    expect(d.on, isFalse);
    d.about(draws: true, inPicture: false);
    d.setOn(true);
    expect(d.on, isTrue);
    d.about(draws: false, inPicture: false);
    expect(d.on, isFalse);
    expect(d.offered, isFalse);
  });

  test('Laser to start, then the tool picked', () {
    final d = session();
    expect(d.tool, DrawTool.laser);
    d.setTool(DrawTool.box);
    d.setOn(false);
    d.setOn(true);
    expect(d.tool, DrawTool.box, reason: 'kept while the session lasts');
  });

  test('a stroke is sent every 33 ms while drawn, the rest at once on up', () {
    fakeAsync((async) {
      final d = session()..setTool(DrawTool.pen)..color = '#5fb4ff';
      d.begin(const Offset(0.1, 0.2));
      d.move(const Offset(0.11, 0.2));
      expect(sent, isEmpty);
      async.elapse(const Duration(milliseconds: 33));
      expect(sent, <Object?>[
        <String, Object?>{'s': 1, 't': 'pen', 'c': '#5fb4ff', 'w': 40, 'p': <int>[1000, 2000, 1100, 2000]},
      ]);
      async.elapse(const Duration(milliseconds: 100));
      expect(sent, hasLength(1), reason: 'nothing new, nothing sent');
      d.move(const Offset(0.12, 0.21));
      d.end();
      expect(sent.last, <String, Object?>{'s': 1, 't': 'pen', 'c': '#5fb4ff', 'w': 40, 'p': <int>[1200, 2100], 'e': 1});
      async.elapse(const Duration(seconds: 1));
      expect(sent, hasLength(2), reason: 'the batches stop with the stroke');
      d.begin(const Offset(0.5, 0.5));
      d.end();
      expect(sent.last['s'], 2, reason: 'ids go up');
    });
  });

  test('an arrow sends both its ends each time', () {
    fakeAsync((async) {
      final d = session()..setTool(DrawTool.arrow);
      d.begin(const Offset(0.1, 0.1));
      d.move(const Offset(0.4, 0.5));
      d.end();
      expect(sent.single['p'], <int>[1000, 1000, 4000, 5000]);
      expect(d.board.strokes.single.points.map((p) => (p.$1, p.$2)), <(int, int)>[(1000, 1000), (4000, 5000)]);
    });
  });

  test('drawn here at once, before the batch goes', () {
    fakeAsync((async) {
      final d = session()..setTool(DrawTool.pen);
      d.begin(const Offset(0.1, 0.1));
      d.move(const Offset(0.2, 0.2));
      expect(sent, isEmpty);
      final s = d.board.strokes.single;
      expect((s.from, s.id, s.points.length), ('me', 1, 2));
      d.end();
    });
  });

  test('Undo takes back my newest stroke still shown; Clear all of mine', () {
    fakeAsync((async) {
      final d = session()..setTool(DrawTool.pen);
      for (var i = 0; i < 2; i++) {
        d.begin(Offset(0.1 * (i + 1), 0.1));
        d.end();
      }
      sent.clear();
      d.undo();
      expect(sent.single, <String, Object?>{'undo': 2});
      expect(d.board.strokes.map((s) => s.id), <int>[1]);
      d.clear();
      expect(sent.last, <String, Object?>{'clear': 1});
      expect(d.board.strokes, isEmpty);
      sent.clear();
      d.undo();
      expect(sent, isEmpty, reason: 'nothing of mine left');
    });
  });

  test('Undo skips what has faded', () {
    fakeAsync((async) {
      final d = session()..setTool(DrawTool.pen);
      d.begin(const Offset(0.1, 0.1));
      d.end();
      clock += fadeAfterMs + fadeMs + 1;
      sent.clear();
      d.undo();
      expect(sent, isEmpty);
    });
  });

  test('Keep: sent on and off, and again after a reconnect while on', () {
    final d = session();
    d.setKeep(true);
    expect(sent.last, <String, Object?>{'keep': true});
    expect(d.board.keeps('me'), isTrue);
    sent.clear();
    d.reset();
    d.about(draws: true, inPicture: false);
    expect(sent.single, <String, Object?>{'keep': true});
    d.setKeep(false);
    expect(sent.last, <String, Object?>{'keep': false});
  });

  test('a second finger drops the stroke (undone there if any was sent) and pinches', () {
    fakeAsync((async) {
      final d = session()..setTool(DrawTool.pen);
      final pinches = <double>[];
      final input = DrawInput(d, at: (p) => Offset(p.dx / 1000, p.dy / 1000), pinch: (scale, _, _) => pinches.add(scale));
      input.handle(const PointerDownEvent(pointer: 1, position: Offset(100, 100)));
      input.handle(const PointerMoveEvent(pointer: 1, position: Offset(120, 100)));
      async.elapse(const Duration(milliseconds: 40));
      expect(sent, hasLength(1));
      input.handle(const PointerDownEvent(pointer: 2, position: Offset(300, 100)));
      expect(sent.last, <String, Object?>{'undo': 1});
      expect(d.board.strokes, isEmpty);
      input.handle(const PointerMoveEvent(pointer: 2, position: Offset(320, 100)));
      expect(pinches.single, closeTo(200 / 180, 1e-9));
      input.handle(const PointerUpEvent(pointer: 2, position: Offset(320, 100)));
      input.handle(const PointerMoveEvent(pointer: 1, position: Offset(140, 100)));
      input.handle(const PointerUpEvent(pointer: 1, position: Offset(140, 100)));
      async.elapse(const Duration(milliseconds: 100));
      expect(sent, hasLength(2), reason: 'the finger left over draws nothing');
    });
  });

  test('a second finger before anything was sent: nothing to take back', () {
    fakeAsync((async) {
      final d = session();
      final input = DrawInput(d, at: (p) => p / 1000, pinch: (_, _, _) {});
      input.handle(const PointerDownEvent(pointer: 1, position: Offset(100, 100)));
      input.handle(const PointerDownEvent(pointer: 2, position: Offset(300, 100)));
      async.elapse(const Duration(milliseconds: 100));
      expect(sent, isEmpty);
    });
  });

  test('the mouse draws with its main button only; a pen or stylus at once', () {
    fakeAsync((async) {
      final d = session();
      final input = DrawInput(d, at: (p) => p / 1000, pinch: (_, _, _) {});
      expect(input.handle(const PointerDownEvent(pointer: 1, kind: PointerDeviceKind.mouse, buttons: kSecondaryButton)), isTrue);
      expect(input.handle(const PointerUpEvent(pointer: 1, kind: PointerDeviceKind.mouse)), isTrue);
      expect(sent, isEmpty);
      expect(input.handle(const PointerHoverEvent(kind: PointerDeviceKind.mouse, position: Offset(5, 5))), isTrue, reason: 'no moves to the computer');
      input.handle(const PointerDownEvent(pointer: 2, kind: PointerDeviceKind.stylus, position: Offset(500, 500)));
      input.handle(const PointerUpEvent(pointer: 2, kind: PointerDeviceKind.stylus, position: Offset(500, 500)));
      expect(sent.single['p'], <int>[5000, 5000]);
    });
  });

  test('out of Draw nothing is taken, but a stroke begun in it is to its end', () {
    fakeAsync((async) {
      final d = session();
      final input = DrawInput(d, at: (p) => p / 1000, pinch: (_, _, _) {});
      input.handle(const PointerDownEvent(pointer: 1, kind: PointerDeviceKind.mouse, buttons: kPrimaryButton));
      d.setOn(false);
      expect(input.handle(const PointerUpEvent(pointer: 1, kind: PointerDeviceKind.mouse)), isTrue);
      expect(input.handle(const PointerDownEvent(pointer: 2, kind: PointerDeviceKind.mouse, buttons: kPrimaryButton)), isFalse);
      expect(input.handle(const PointerHoverEvent(kind: PointerDeviceKind.mouse)), isFalse);
    });
  });

  test("with strokes in the picture: mine go 400 ms after they end, others' aren't drawn", () {
    fakeAsync((async) {
      final d = session(inPicture: true)..setTool(DrawTool.pen);
      d.begin(const Offset(0.1, 0.1));
      d.end();
      expect(d.hidden, isEmpty);
      async.elapse(const Duration(milliseconds: 399));
      expect(d.hidden, isEmpty);
      async.elapse(const Duration(milliseconds: 1));
      expect(d.hidden, <int>{1});
      expect(d.newest, 1, reason: 'still there to Undo');
      d.remote(jsonEncode(<String, Object?>{'s': 1, 't': 'pen', 'c': '#f06a7e', 'w': 40, 'p': <int>[1, 1], 'from': 'k1', 'name': 'Sam'}));
      expect(d.board.strokes.where((s) => s.from != 'me'), isEmpty);
    });
  });

  test("without: others' strokes are drawn by who drew them, and a reconnect clears all", () {
    final d = session();
    d.remote(jsonEncode(<String, Object?>{'s': 1, 't': 'pen', 'c': '#f06a7e', 'w': 40, 'p': <int>[1, 1], 'from': 'k1', 'name': 'Sam'}));
    d.remote(jsonEncode(<String, Object?>{'s': 1, 't': 'box', 'c': '#3dd9a4', 'w': 40, 'p': <int>[1, 1, 9, 9], 'from': 'k2'}));
    d.remote('not json');
    d.remote(jsonEncode(<String, Object?>{'s': 3, 't': 'pen', 'p': <int>[1, 1]}));
    expect(d.board.strokes.map((s) => (s.from, s.id, s.color)), <(String, int, String)>[('r:k1', 1, '#f06a7e'), ('r:k2', 1, '#3dd9a4')]);
    d.remote(jsonEncode(<String, Object?>{'clear': 1, 'from': 'k1'}));
    expect(d.board.strokes.single.from, 'r:k2');
    d.reset();
    expect(d.board.strokes, isEmpty);
  });

  test('D toggles Draw only where keys stay here; Esc leaves it', () {
    DrawKey key(LogicalKeyboardKey k, {bool on = false, bool offered = true, bool toComputer = false, bool modifiers = false}) =>
        drawKeyFor(k, on: on, offered: offered, keysToComputer: toComputer, modifiers: modifiers);
    expect(key(LogicalKeyboardKey.keyD), DrawKey.toggle);
    expect(key(LogicalKeyboardKey.keyD, on: true), DrawKey.toggle);
    expect(key(LogicalKeyboardKey.keyD, toComputer: true), DrawKey.none, reason: 'typing into the computer');
    expect(key(LogicalKeyboardKey.keyD, offered: false), DrawKey.none);
    expect(key(LogicalKeyboardKey.keyD, modifiers: true), DrawKey.none);
    expect(key(LogicalKeyboardKey.escape, on: true, toComputer: true), DrawKey.leave);
    expect(key(LogicalKeyboardKey.escape), DrawKey.none, reason: 'not in Draw: Esc is the computer\'s');
    // The color picker open: Esc closes it first, the next leaves.
    expect(
      drawKeyFor(LogicalKeyboardKey.escape, on: true, offered: true, keysToComputer: false, modifiers: false, picking: true),
      DrawKey.closePicker,
    );
    expect(
      drawKeyFor(LogicalKeyboardKey.escape, on: true, offered: true, keysToComputer: false, modifiers: true, picking: true),
      DrawKey.none,
      reason: 'with a modifier held, not Draw\'s',
    );
    expect(key(LogicalKeyboardKey.escape, on: true, modifiers: true), DrawKey.none);
  });
}
