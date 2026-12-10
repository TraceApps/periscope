import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/widgets/spinner.dart';

// The app's spinner is the web console's .spinner: one turn every 800 ms at
// a steady speed, and still (nothing ticking) with motion turned down.
void main() {
  Widget app({bool calm = false}) => MaterialApp(
    theme: buildTheme(Brightness.dark),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: calm),
      child: const Center(child: PsSpinner()),
    ),
  );

  double turns(WidgetTester t) => t
      .widget<RotationTransition>(
        find.descendant(
          of: find.byType(PsSpinner),
          matching: find.byType(RotationTransition),
        ),
      )
      .turns
      .value;

  testWidgets('turns at a steady 800 ms a turn, 20 across', (t) async {
    await t.pumpWidget(app());
    expect(t.getSize(find.byType(PsSpinner)), const Size(20, 20));
    await t.pump(const Duration(milliseconds: 200));
    expect(turns(t), closeTo(0.25, 0.001));
    await t.pump(const Duration(milliseconds: 200));
    expect(turns(t), closeTo(0.5, 0.001));
    await t.pump(const Duration(milliseconds: 500));
    expect(turns(t), closeTo(0.125, 0.001));
  });

  testWidgets('holds still with motion turned down', (t) async {
    await t.pumpWidget(app(calm: true));
    await t.pump(const Duration(milliseconds: 300));
    expect(turns(t), 0);
    expect(t.binding.hasScheduledFrame, isFalse);
  });
}
