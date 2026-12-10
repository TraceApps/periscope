import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/widgets/loading_bar.dart';

// The app's thin "working" bar is the web console's .loadbar: a bar 40% of
// the track sliding from off its left (-40%) to past its right (100%) every
// 1.1 s on CSS's ease-in-out; with motion turned down, still and whole.
void main() {
  Widget app({bool calm = false}) => MaterialApp(
    theme: buildTheme(Brightness.dark),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: calm),
      child: const Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 300, child: PsLoadingBar()),
      ),
    ),
  );

  testWidgets('slides 40% across from off the left to off the right', (t) async {
    await t.pumpWidget(app());
    Rect bar() => t.getRect(find.byType(Positioned));
    expect(bar().left, -120);
    expect(bar().width, 120);
    await t.pump(const Duration(milliseconds: 550));
    // Halfway in time is halfway along ease-in-out: -120 + 0.5 * 420.
    expect(bar().left, closeTo(90, 0.5));
    await t.pump(const Duration(milliseconds: 549));
    expect(bar().left, closeTo(300, 1));
  });

  testWidgets('holds still with motion turned down', (t) async {
    await t.pumpWidget(app(calm: true));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(Positioned), findsNothing);
    expect(t.binding.hasScheduledFrame, isFalse);
  });
}
