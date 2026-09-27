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
      // Long-press opens the host's actions; Edit is one of them.
      await tester.longPress(find.text('Office Desktop').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit').last);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/editor_${device.name}.png'),
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/editor_${device.name}_lower.png'),
      );
    });
  }
}
