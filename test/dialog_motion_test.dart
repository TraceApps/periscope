import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/core/widgets/dialog_motion.dart';

// Dialogs move as the web console's: in over Tk.move on Tk.ease, up 12 and
// from 98%; out over Tk.quick, a fade starting slowly (CSS's var(--exit));
// at once with motion turned down.
void main() {
  late BuildContext ctx;
  Widget app({bool calm = false}) => MaterialApp(
    theme: buildTheme(Brightness.dark),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: calm),
      child: child!,
    ),
    home: Builder(builder: (c) => (ctx = c, const SizedBox.expand()).$2),
  );
  double opacity(WidgetTester t) => t
      .widget<Opacity>(
        find.ancestor(of: find.text('Hi'), matching: find.byType(Opacity)).first,
      )
      .opacity;

  testWidgets('arrives on ease over move, leaves on exit over quick', (t) async {
    await t.pumpWidget(app());
    showPsDialog<void>(context: ctx, builder: (_) => const Text('Hi'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 120));
    expect(opacity(t), closeTo(Tk.ease.transform(0.5), 0.01));
    await t.pumpAndSettle();
    expect(opacity(t), 1);
    Navigator.of(ctx).pop();
    await t.pump();
    await t.pump(const Duration(milliseconds: 40));
    // A quarter of the way out: 1 - exit(0.25), as CSS has it.
    expect(opacity(t), closeTo(1 - Tk.exit.transform(0.25), 0.01));
    await t.pump(const Duration(milliseconds: 121));
    expect(find.text('Hi'), findsNothing);
  });

  testWidgets('at once with motion turned down', (t) async {
    await t.pumpWidget(app(calm: true));
    showPsDialog<void>(context: ctx, builder: (_) => const Text('Hi'));
    await t.pump();
    await t.pump();
    expect(opacity(t), 1);
    Navigator.of(ctx).pop();
    await t.pump();
    await t.pump();
    expect(find.text('Hi'), findsNothing);
  });
}
