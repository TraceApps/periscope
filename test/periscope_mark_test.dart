import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/widgets/periscope_mark.dart';

/// With motion turned down, the connecting mark keeps going gently (still
/// water, pings at half speed), as the web console's and the browser
/// viewer's under prefers-reduced-motion, rather than freezing.
void main() {
  Future<MarkPainter> paintedAt(WidgetTester tester, {required bool calm, required Duration after}) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: calm),
        child: const Center(child: PeriscopeMark(size: 84, animate: true)),
      ),
    ));
    await tester.pump(after);
    final paint = tester.widget<CustomPaint>(
      find.descendant(of: find.byType(PeriscopeMark), matching: find.byType(CustomPaint)),
    );
    return paint.painter! as MarkPainter;
  }

  testWidgets('reduced motion still animates, calmly', (tester) async {
    final p = await paintedAt(tester, calm: true, after: const Duration(milliseconds: 500));
    expect(p.time, isNotNull, reason: 'the clock runs');
    expect(p.time!, greaterThan(0));
    expect(p.calm, isTrue);
  });

  testWidgets('full motion is not calm', (tester) async {
    final p = await paintedAt(tester, calm: false, after: const Duration(milliseconds: 500));
    expect(p.time, isNotNull);
    expect(p.calm, isFalse);
  });

  testWidgets('a still mark has no clock', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: const Center(child: PeriscopeMark(size: 84)),
    ));
    final paint = tester.widget<CustomPaint>(
      find.descendant(of: find.byType(PeriscopeMark), matching: find.byType(CustomPaint)),
    );
    expect((paint.painter! as MarkPainter).time, isNull);
  });
}
