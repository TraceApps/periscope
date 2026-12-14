import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/widgets/focus_ring.dart';

void main() {
  const screen = Size(1000, 800);

  test('a control gets a ring 2 px out, centered on its 2 px line', () {
    final ring = FocusRing.ringFor(
      const Rect.fromLTWH(100, 100, 120, 48),
      screen,
      textField: false,
    );
    expect(ring, const Rect.fromLTWH(97, 97, 126, 54));
  });

  test('text fields and work areas get none', () {
    const box = Rect.fromLTWH(100, 100, 120, 48);
    expect(FocusRing.ringFor(box, screen, textField: true), isNull);
    expect(
      FocusRing.ringFor(const Rect.fromLTWH(0, 0, 1000, 400), screen, textField: false),
      isNull,
    );
    expect(FocusRing.ringFor(Rect.zero, screen, textField: false), isNull);
  });

  testWidgets('shown after a key, gone after a touch', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        builder: (context, child) => FocusRing(child: child!),
        home: Scaffold(
          body: Center(
            child: OutlinedButton(onPressed: () {}, child: const Text('Help Someone')),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.pump();
    expect(FocusManager.instance.highlightMode, FocusHighlightMode.traditional);
    final button = tester.getRect(find.byType(OutlinedButton));
    // Around the button as drawn (inside its taller tap area), 2 px out.
    final drawn = tester.getRect(
      find.descendant(of: find.byType(OutlinedButton), matching: find.byType(Material)),
    );
    expect(find.byType(FocusRing), _ringAt(drawn.inflate(3)));
    expect(button.contains(drawn.center), isTrue);
    await tester.tap(find.byType(OutlinedButton));
    await tester.pump();
    await tester.pump();
    expect(find.byType(FocusRing), _ringAt(null));
  });
}

Matcher _ringAt(Rect? want) => _RingAt(want);

class _RingAt extends Matcher {
  _RingAt(this.want);
  final Rect? want;
  @override
  bool matches(dynamic item, Map matchState) {
    final f = item as Finder;
    final painter = (f.evaluate().single as StatefulElement)
        .findRenderObject()!;
    Rect? got;
    void visit(RenderObject r) {
      if (r is RenderCustomPaint &&
          r.painter.runtimeType.toString() == '_RingPainter') {
        final p = r.painter as dynamic;
        got = (p.ring as ValueNotifier<Rect?>).value;
      }
      r.visitChildren(visit);
    }
    visit(painter);
    matchState['got'] = got;
    return got == want;
  }

  @override
  Description describe(Description d) => d.add('ring at $want');
  @override
  Description describeMismatch(item, Description d, Map s, bool v) =>
      d.add('ring at ${s['got']}');
}
