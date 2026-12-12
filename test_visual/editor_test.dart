import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_shell.dart';

import 'harness.dart';

void main() {
  setUpAll(loadFonts);
  for (final device in Device.common) {
    testWidgets('editor ${device.name}', (tester) async {
      final scope = (await tester.runAsync(seededScope))!;
      await shot(
        tester,
        'editor_base',
        const AppShell(),
        scope: scope,
        device: device,
      );
      // Long-press opens the host's actions; Edit is one of them. Its card
      // can be below a short screen's end.
      await tester.ensureVisible(find.text('Office Desktop').first);
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Office Desktop').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit').last);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/editor_${device.name}.png'),
      );
      await tester.drag(_form(), const Offset(0, -8000));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/editor_${device.name}_lower.png'),
      );
      // Only customized settings show; the button adds one, and its x
      // puts it back.
      expect(find.text('Share Clipboard'), findsNothing);
      await tester.tap(find.text('Customize for This Host'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share Clipboard').last);
      await tester.pumpAndSettle();
      await tester.drag(_form(), const Offset(0, -8000));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Use the App Default'), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/editor_${device.name}_override.png'),
      );
      await tester.tap(find.byTooltip('Use the App Default'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Use the App Default'), findsNothing);

      // RDP's desktop effects: four switches set by Quality, and one
      // moved is this host's own.
      await tester.tap(find.text('Customize for This Host'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Desktop Effects').last);
      await tester.pumpAndSettle();
      await tester.drag(_form(), const Offset(0, -8000));
      await tester.pumpAndSettle();
      expect(find.text('Set by Quality'), findsNWidgets(4));
      await tester.tap(find.text('Wallpaper'));
      await tester.pumpAndSettle();
      expect(find.text('Set by Quality'), findsNWidgets(3));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/editor_${device.name}_effects.png'),
      );
      // Its connection checks time out against a documentation address
      // (nothing real is ever reached); let them.
      await tester.pump(const Duration(seconds: 30));
    });
  }
}

/// The editor's own scroller: a list, or two columns on a wide window.
Finder _form() => find
    .descendant(of: find.byType(Form), matching: find.byType(Scrollable))
    .first;
