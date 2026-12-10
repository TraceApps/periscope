import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/widgets/toast.dart';

// A toast keeps still with motion turned down, as the web console's: the
// snackbar's own rise and fade otherwise play regardless.
void main() {
  Future<BuildContext> app(WidgetTester t, {required bool calm}) async {
    late BuildContext ctx;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(disableAnimations: calm),
          // As main.dart: a messenger under the motion choice.
          child: ScaffoldMessenger(child: child!),
        ),
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    return ctx;
  }

  double opacity(WidgetTester t) => t
      .widgetList<FadeTransition>(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.byType(FadeTransition),
        ),
      )
      .first
      .opacity
      .value;

  testWidgets('a toast rises and fades in over 250 ms', (t) async {
    showToast(await app(t, calm: false), 'Saved.');
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(opacity(t), 0);
    await t.pump(const Duration(milliseconds: 250));
    expect(opacity(t), 1);
  });

  testWidgets('with less motion it shows at once', (t) async {
    showToast(await app(t, calm: true), 'Saved.');
    await t.pump();
    await t.pump();
    expect(opacity(t), 1);
    // And goes at once.
    ScaffoldMessenger.of(t.element(find.byType(Scaffold)))
        .hideCurrentSnackBar();
    await t.pump();
    await t.pump();
    expect(find.byType(SnackBar), findsNothing);
  });
}
