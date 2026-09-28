import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_shell.dart';

import 'harness.dart';

/// Every page at every size: a phone, an unfolded foldable, a laptop, a
/// 1080p monitor and 4K at 100%, so a wide window shows more rather than a
/// column lost in the middle, and a narrow one still fits.
void main() {
  setUpAll(loadFonts);

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  const sections = <String>[
    'Appearance',
    'Remote Desktop',
    'Touch and Input',
    'Security',
    'Backup and Restore',
    'About',
  ];

  for (final device in <Device>[
    Device.fold,
    Device.desktop,
    Device.wide,
    Device.uhd,
  ]) {
    testWidgets('settings ${device.name}', (tester) async {
      final scope = (await tester.runAsync(seededScope))!;
      await shot(
        tester,
        'adaptive_base',
        const AppShell(),
        scope: scope,
        device: device,
      );
      // Settings, from the rail.
      await tester.tap(find.text('Settings').first);
      await tester.pumpAndSettle();
      for (final section in sections) {
        await tester.tap(find.text(section).first);
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'shots/adaptive_settings_${section.toLowerCase().replaceAll(' ', '_')}_${device.name}.png',
          ),
        );
      }
      await done(tester);
    });
  }
}
