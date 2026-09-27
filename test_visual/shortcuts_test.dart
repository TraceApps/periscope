import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_shell.dart';
import 'package:periscope/features/hosts/ui/hosts_screen.dart';

import 'harness.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('shortcuts search, connect by name, and list themselves', (
    tester,
  ) async {
    final scope = (await tester.runAsync(seededScope))!;
    await shot(
      tester,
      'shortcuts_base',
      const AppShell(),
      scope: scope,
      device: Device.desktop,
    );
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    // From Settings, Ctrl+K comes back to the hosts with the search ready.
    await press(LogicalKeyboardKey.comma);
    expect(find.text('Appearance'), findsWidgets);
    await press(LogicalKeyboardKey.keyK);
    final search = tester.widget<TextField>(find.byType(TextField).first);
    expect(search.focusNode?.hasFocus, isTrue);

    await tester.enterText(find.byType(TextField).first, 'rasp');
    await tester.pumpAndSettle();
    Finder inHosts(String text) => find.descendant(
      of: find.byType(HostsScreen),
      matching: find.text(text),
    );
    expect(inHosts('Office Desktop'), findsNothing);
    expect(inHosts('Raspberry Pi'), findsOneWidget);

    await press(LogicalKeyboardKey.slash);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/shortcuts_desktop_dark.png'),
    );
    expect(find.text('Keyboard Shortcuts'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
