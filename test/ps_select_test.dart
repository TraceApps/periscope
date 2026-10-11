import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/widgets/ps_select.dart';

/// The app's dropdown works as the web console's Select: a tap or the
/// arrow keys open it, a letter jumps, Enter picks, and one that can't be
/// changed doesn't open.
void main() {
  Future<List<String>> pump(WidgetTester tester, {bool enabled = true}) async {
    final picked = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: PsSelect<String>(
                value: 'b',
                decoration: const InputDecoration(labelText: 'Works For'),
                options: const <(String, String)>[
                  ('a', '15 minutes'),
                  ('b', '1 hour'),
                  ('c', '8 hours'),
                  ('d', '1 day'),
                ],
                onChanged: enabled ? picked.add : null,
              ),
            ),
          ),
        ),
      ),
    );
    return picked;
  }

  testWidgets('a tap opens it, the current one ticked, a pick says so', (
    tester,
  ) async {
    final picked = await pump(tester);
    await tester.tap(find.text('1 hour'));
    await tester.pumpAndSettle();
    expect(find.text('8 hours'), findsOneWidget);
    await tester.tap(find.text('8 hours'));
    await tester.pumpAndSettle();
    expect(picked, <String>['c']);
    expect(find.text('15 minutes'), findsNothing);
  });

  testWidgets('the keyboard: down opens it, a letter jumps, Enter picks', (
    tester,
  ) async {
    final picked = await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('15 minutes'), findsOneWidget);
    // From "1 hour", the next starting with 1 is "1 day".
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, <String>['d']);
  });

  testWidgets("one that can't be changed doesn't open", (tester) async {
    await pump(tester, enabled: false);
    await tester.tap(find.text('1 hour'));
    await tester.pumpAndSettle();
    expect(find.text('15 minutes'), findsNothing);
  });
}
