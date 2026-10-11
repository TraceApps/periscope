import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/app/app_shell.dart';
import 'package:periscope/features/hosts/ui/hosts_screen.dart';
import 'package:periscope/features/sessions/sessions_view.dart';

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

    // From Settings, Ctrl+F comes back to the hosts with the search ready.
    await press(LogicalKeyboardKey.comma);
    expect(find.text('Appearance'), findsWidgets);
    await press(LogicalKeyboardKey.keyF);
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

  testWidgets('Ctrl+K: the command bar finds places, verbs and addresses', (
    tester,
  ) async {
    final scope = (await tester.runAsync(seededScope))!;
    await shot(
      tester,
      'command_base',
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

    Finder bar() => find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          w.decoration?.hintText ==
              'A name or an address, or wake, files, page, share',
    );

    // From anywhere: here, Settings.
    await press(LogicalKeyboardKey.comma);
    await press(LogicalKeyboardKey.keyK);
    expect(bar(), findsOneWidget);
    // Nothing typed: the places to go to.
    expect(find.text('Go To'), findsOneWidget);
    expect(find.text('Sessions'), findsWidgets);

    await tester.enterText(bar(), 'files rasp');
    await tester.pumpAndSettle();
    expect(find.text('Files on Raspberry Pi'), findsOneWidget);
    // A verb said: no places.
    expect(find.text('Go To'), findsNothing);

    await tester.enterText(bar(), '192.0.2.99');
    await tester.pumpAndSettle();
    expect(find.text('Connect to 192.0.2.99'), findsOneWidget);

    await tester.enterText(bar(), 'r');
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/command_desktop_dark.png'),
    );

    // Enter goes to the one that's lit; the arrows move it.
    await tester.enterText(bar(), 'sess');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(bar(), findsNothing);
    expect(find.byType(SessionsView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets("a phone keyboard's Done filters, it doesn't connect", (
    tester,
  ) async {
    // flutter_test runs as Android unless told otherwise.
    expect(defaultTargetPlatform, TargetPlatform.android);
    final scope = (await tester.runAsync(seededScope))!;
    await shot(
      tester,
      'shortcuts_phone_base',
      const AppShell(),
      scope: scope,
      device: Device.phone,
    );
    await tester.enterText(find.byType(TextField).first, 'rasp');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final app = AppScope.of(tester.element(find.byType(AppShell)));
    expect(app.sessions.sessions, isEmpty);
    // Still filtered to the match, with the search as typed.
    expect(find.text('rasp'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
