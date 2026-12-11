// Draw's bar, hint and layer in a session (next4-design.html section 2;
// the browser viewer's look the same), and how the session screen hooks
// them in: the button only when the computer's About says it draws, while
// only watching too, before Chat; every pointer event through Draw first;
// D and Esc.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/features/draw/draw_logic.dart';
import 'package:periscope/features/draw/draw_session.dart';
import 'package:periscope/features/session/widgets/draw_bar.dart';
import 'package:periscope/features/session/widgets/draw_layer.dart';
import 'package:periscope/l10n/l10n.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: buildTheme(Brightness.dark),
  home: Scaffold(body: child),
);

void main() {
  late List<Map<String, Object?>> sent;
  var clock = 1000;
  DrawSession session() {
    sent = <Map<String, Object?>>[];
    return DrawSession(send: (j) => sent.add((jsonDecode(j) as Map).cast<String, Object?>()), clock: () => clock)
      ..about(draws: true, inPicture: false)
      ..setOn(true);
  }

  Future<void> pumpBar(WidgetTester t, DrawSession d, {bool touch = false, double? maxWidth, ValueChanged<String>? onColor, VoidCallback? onKeepOn}) async {
    await t.pumpWidget(_app(Align(
      alignment: Alignment.bottomCenter,
      child: ListenableBuilder(
        listenable: d,
        builder: (_, _) => DrawBar(draw: d, touch: touch, maxWidth: maxWidth, onColor: onColor ?? (_) {}, onKeepOn: onKeepOn),
      ),
    )));
  }

  testWidgets('the tools, the color, Undo, Clear and Keep, in that order, each with its name', (t) async {
    await pumpBar(t, session());
    final names = <String>[
      for (final w in t.widgetList<Tooltip>(find.descendant(of: find.byType(DrawBar), matching: find.byType(Tooltip)))) w.message!.split('\n').first,
    ];
    expect(names, <String>['Laser', 'Pen', 'Highlighter', 'Arrow', 'Box', 'Your Color', 'Undo', 'Clear', 'Keep']);
    // 34 px buttons with a mouse.
    expect(t.getSize(find.byKey(const ValueKey<String>('draw-pen'))), const Size(34, 34));
  });

  testWidgets('Laser at first; a tool tapped is the one selected', (t) async {
    final d = session();
    await pumpBar(t, d);
    bool selected(String key) =>
        (t.widget<Ink>(find.descendant(of: find.byKey(ValueKey<String>(key)), matching: find.byType(Ink))).decoration! as BoxDecoration).color != null;
    expect(selected('draw-laser'), isTrue);
    await t.tap(find.byKey(const ValueKey<String>('draw-highlighter')));
    await t.pump();
    expect(d.tool, DrawTool.highlighter);
    expect(selected('draw-highlighter'), isTrue);
    expect(selected('draw-laser'), isFalse);
  });

  testWidgets('Undo, Clear and Keep send what the computer takes', (t) async {
    final d = session()..setTool(DrawTool.pen);
    fakeAsync((_) {
      d.begin(const Offset(0.2, 0.2));
      d.end();
    });
    await pumpBar(t, d);
    sent.clear();
    await t.tap(find.byKey(const ValueKey<String>('draw-undo')));
    await t.tap(find.byKey(const ValueKey<String>('draw-clear')));
    await t.tap(find.byKey(const ValueKey<String>('draw-keep')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey<String>('draw-keep')));
    await t.pump();
    expect(sent, <Object?>[
      <String, Object?>{'undo': 1},
      <String, Object?>{'clear': 1},
      <String, Object?>{'keep': true},
      <String, Object?>{'keep': false},
    ]);
  });

  testWidgets('the color: tap or long-press opens the six, the pick is kept', (t) async {
    final d = session();
    String? kept;
    await pumpBar(t, d, onColor: (c) => kept = c);
    expect(find.text('Pick a Color'), findsNothing);
    await t.tap(find.byKey(const ValueKey<String>('draw-color')));
    await t.pump();
    expect(find.text('Pick a Color'), findsOneWidget);
    for (final c in drawPalette) {
      expect(find.byKey(ValueKey<String>('draw-color-$c')), findsOneWidget);
    }
    await t.tap(find.byKey(const ValueKey<String>('draw-color-#c58bff')));
    await t.pump();
    expect((d.color, kept), ('#c58bff', '#c58bff'));
    expect(find.text('Pick a Color'), findsNothing);
    await t.longPress(find.byKey(const ValueKey<String>('draw-color')));
    await t.pump();
    expect(find.text('Pick a Color'), findsOneWidget);
  });

  testWidgets("on a 390-wide phone it fits, each button's hit area 40 to 44 across and 44 tall", (t) async {
    t.view.physicalSize = const Size(390, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await pumpBar(t, session(), touch: true, maxWidth: 390 - 16);
    final bar = t.getSize(find.byType(DrawBar));
    expect(bar.width, lessThanOrEqualTo(374));
    final cell = t.getSize(find.byKey(const ValueKey<String>('draw-pen')));
    expect(cell.height, 44);
    expect(cell.width, inInclusiveRange(40, 44));
    expect(t.takeException(), isNull);
  });

  testWidgets('Keep turned on is said (a touch screen has no tip), turned off is not', (t) async {
    final d = session();
    var said = 0;
    await pumpBar(t, d, onKeepOn: () => said++);
    await t.tap(find.byKey(const ValueKey<String>('draw-keep')));
    await t.pump();
    expect((d.keep, said), (true, 1));
    await t.tap(find.byKey(const ValueKey<String>('draw-keep')));
    await t.pump();
    expect((d.keep, said), (false, 1));
  });

  testWidgets("icons as the session bar's: 20 with a mouse, 22 on touch, full strength", (t) async {
    double size() => t.widget<RichText>(find.descendant(of: find.byKey(const ValueKey<String>('draw-pen')), matching: find.byType(RichText))).text.style!.fontSize!;
    Color? color() => t.widget<RichText>(find.descendant(of: find.byKey(const ValueKey<String>('draw-undo')), matching: find.byType(RichText))).text.style!.color;
    await pumpBar(t, session());
    expect(size(), 20);
    expect(color(), PsColors.dark.textPrimary);
    await pumpBar(t, session(), touch: true);
    expect(size(), 22);
  });

  testWidgets("the colors a finger's size on touch (44), 34 with a mouse; within a 390 phone's bar", (t) async {
    t.view.physicalSize = const Size(390, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final d = session()..setPicking(true);
    await pumpBar(t, d, touch: true, maxWidth: 390 - 16);
    await t.pump();
    expect(t.getSize(find.byKey(const ValueKey<String>('draw-color-#c58bff'))).width, 44);
    expect(t.takeException(), isNull);
    final bar = t.getRect(find.byType(DrawBar));
    expect(bar.width, lessThanOrEqualTo(374));
    await pumpBar(t, d);
    await t.pump();
    expect(t.getSize(find.byKey(const ValueKey<String>('draw-color-#c58bff'))).width, 34);
  });

  testWidgets('the hint: clicks with Esc to stop on a computer, taps on a touch screen', (t) async {
    await t.pumpWidget(_app(const Center(child: DrawHint(touch: false))));
    expect(find.textContaining("Drawing. Your clicks don't reach the computer."), findsOneWidget);
    expect(find.textContaining('Esc to stop', findRichText: true), findsOneWidget);
    await t.pumpWidget(_app(const Center(child: DrawHint(touch: true))));
    expect(find.textContaining("Drawing. Your taps don't reach the computer.", findRichText: true), findsOneWidget);
    expect(find.textContaining('Esc to stop', findRichText: true), findsNothing);
  });

  testWidgets('the layer draws each tool, fades on its own, and takes no input', (t) async {
    clock = 1000;
    final d = session();
    var tapped = 0;
    await t.pumpWidget(_app(Stack(
      children: <Widget>[
        Positioned.fill(child: GestureDetector(onTap: () => tapped++)),
        Positioned.fill(child: DrawLayer(draw: d)),
      ],
    )));
    fakeAsync((_) {
      for (final (i, tool) in DrawTool.values.indexed) {
        d.setTool(tool);
        d.begin(Offset(0.1 + i * 0.15, 0.2));
        d.move(Offset(0.15 + i * 0.15, 0.4));
        d.end();
      }
    });
    await t.pump();
    final painter = t.widget<CustomPaint>(find.descendant(of: find.byType(DrawLayer), matching: find.byType(CustomPaint))).painter! as DrawPainter;
    expect(painter.board.strokes, hasLength(DrawTool.values.length));
    await t.tapAt(const Offset(400, 300));
    expect(tapped, 1, reason: 'taps go through it');
    // The laser gone in under a second, the rest after 4 s and the fade.
    clock += 800;
    await t.pump(const Duration(milliseconds: 800));
    expect(d.board.strokes.map((s) => s.tool), isNot(contains(DrawTool.laser)));
    clock += fadeAfterMs + fadeMs;
    await t.pump(const Duration(milliseconds: fadeAfterMs + fadeMs));
    await t.pump(const Duration(milliseconds: 16));
    expect(d.board.strokes, isEmpty);
    expect(t.takeException(), isNull);
  });

  test('a painter draws every tool without trouble', () {
    final board = DrawBoard();
    for (final (i, tool) in DrawTool.values.indexed) {
      board.apply(<String, Object?>{'s': i + 1, 't': tool.name, 'c': '#e2b451', 'w': tool.width, 'p': <int>[100, 100, 5000, 5000, 9000, 1000], 'e': 1}, 'me', 0);
    }
    board.apply(<String, Object?>{'s': 9, 't': 'pen', 'c': '#e2b451', 'w': 40, 'p': <int>[100, 100]}, 'me', 0);
    final recorder = ui.PictureRecorder();
    DrawPainter(board: board, hidden: const <int>{}, now: 100, revision: 0).paint(Canvas(recorder), const Size(1280, 800));
    recorder.endRecording().dispose();
  });

  group('the session screen', () {
    final app = File('lib/features/session/remote_session_screen.dart').readAsStringSync();
    final draw = File('lib/features/session/session_draw.dart').readAsStringSync();

    test('the button only when About says it draws, while only watching too', () {
      final button = draw.substring(draw.indexOf('Widget? _drawButton('), draw.indexOf('/// What\'s drawn, over'));
      expect(button, contains('if (!_draw.offered) return null;'));
      expect(button, isNot(contains('_viewOnly')));
      expect(button, contains('_draw.on ? l.sessionDrawStop : l.sessionDraw'));
      expect(button, contains('_draw.on ? PsIcons.scribbleFill : PsIcons.scribble'));
      expect(app, contains('_drawAbout(event);'));
      expect(draw, contains('(about.draws, about.drawsInPicture)'));
    });

    test('a phone: Stop Drawing on the bar while drawing, Draw in More otherwise', () {
      expect(app, contains('? (_draw.on ? drawBtn : null) ??\n              viewOnlyBtn ??'));
      expect(app, contains('if (drawBtn != null && contextual != drawBtn)\n                item(_SessionAction.draw, PsIcons.scribble, l.sessionDraw),'));
    });

    test("every pointer event on the picture is Draw's first", () {
      for (final cb in <String>['onPointerDown', 'onPointerMove', 'onPointerUp', 'onPointerCancel', 'onPointerHover']) {
        final at = app.indexOf('              $cb: (e) {');
        expect(at, greaterThan(0), reason: cb);
        expect(app.substring(at, app.indexOf('\n              },', at)), contains('if (_drawPointerEvent(e)) return;'), reason: cb);
      }
      expect(app, contains('if (_drawSignal()) return;'));
      expect(app, contains('if (_drawPanZoom(e)) return;'));
      expect(app, contains('cursor: _drawCursor ??'));
    });

    test('keys: D and Esc before anything goes to the computer', () {
      final key = app.substring(app.indexOf('KeyEventResult _onKey('), app.indexOf('bool _forwardKey('));
      expect(key.indexOf('if (_drawKey(event)) return KeyEventResult.handled;'), lessThan(key.indexOf('_forwardKey(input, event)')));
    });

    test('the board goes with the connection; others drawing come in', () {
      expect(app, contains('case rust.BridgeEvent_AgentDraw(:final json):\n        _drawRemote(json);'));
      expect(RegExp(r'_drawReset\(\);').allMatches(app).length, 2);
    });
  });
}
