import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_shell.dart';
import 'package:periscope/features/settings/settings_screen.dart';

import 'harness.dart';

void main() {
  setUpAll(loadFonts);

  for (final device in Device.values) {
    for (final brightness in Brightness.values) {
      testWidgets('hosts ${device.name} ${brightness.name}', (tester) async {
        final scope = (await tester.runAsync(seededScope))!;
        await shot(
          tester,
          'hosts',
          const AppShell(),
          scope: scope,
          device: device,
          brightness: brightness,
        );
      });
    }
    testWidgets('empty ${device.name}', (tester) async {
      final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
      await shot(
        tester,
        'empty',
        const AppShell(),
        scope: scope,
        device: device,
      );
    });
    testWidgets('settings ${device.name}', (tester) async {
      final scope = (await tester.runAsync(seededScope))!;
      await shot(
        tester,
        'settings',
        const SettingsScreen(),
        scope: scope,
        device: device,
      );
    });
  }
}
