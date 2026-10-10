import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_shell.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/features/power/power_sheet.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/host_actions.dart';
import 'package:periscope/features/settings/settings_screen.dart';

import 'harness.dart';

void main() {
  setUpAll(loadFonts);

  // The grid uses a wide window rather than leaving its sides empty.
  testWidgets('hosts wide', (tester) async {
    final scope = (await tester.runAsync(seededScope))!;
    await shot(
      tester,
      'hosts',
      const AppShell(),
      scope: scope,
      device: Device.wide,
    );
  });

  for (final device in Device.common) {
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
    testWidgets('power ${device.name}', (tester) async {
      final scope = (await tester.runAsync(seededScope))!;
      await shot(
        tester,
        'power',
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () {
                  final hosts = AppScope.of(context).hosts.hosts;
                  showPower(
                    context,
                    hosts.firstWhere((h) => h.label == 'Mini PC'),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
        scope: scope,
        device: device,
        then: (tester) => tester.tap(find.text('Open')),
      );
    });
    testWidgets('actions ${device.name}', (tester) async {
      final scope = (await tester.runAsync(seededScope))!;
      await shot(
        tester,
        'actions',
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () {
                  final hosts = AppScope.of(context).hosts.hosts;
                  showHostActions(
                    context,
                    host: hosts.firstWhere((h) => h.label == 'Office Desktop'),
                    status: Reachability.reachable,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
        scope: scope,
        device: device,
        then: (tester) => tester.tap(find.text('Open')),
      );
    });
    testWidgets('grouped ${device.name}', (tester) async {
      final scope = (await tester.runAsync(() => seededScope(grouped: true)))!;
      await shot(
        tester,
        'grouped',
        const AppShell(),
        scope: scope,
        device: device,
      );
    });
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
    testWidgets('settings search ${device.name}', (tester) async {
      final scope = (await tester.runAsync(seededScope))!;
      await shot(
        tester,
        'settings_search',
        const SettingsScreen(),
        scope: scope,
        device: device,
        then: (tester) async {
          // A setting every device has (App Lock's only show where it can
          // lock, which this one can't).
          await tester.enterText(find.byType(TextField).first, 'black');
          await tester.pump();
          await tester.tap(find.text('Pure Black').first);
        },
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

  for (final page in <String>[
    'Appearance',
    'Remote Desktop',
    'Terminal',
    'Touch and Input',
  ]) {
    testWidgets('settings page $page', (tester) async {
      final scope = (await tester.runAsync(seededScope))!;
      await shot(tester, 'settings_open', const SettingsScreen(), scope: scope);
      await tester.tap(find.text(page));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          'shots/settings_${page.toLowerCase().replaceAll(' ', '_')}_phone.png',
        ),
      );
    });
  }
}
