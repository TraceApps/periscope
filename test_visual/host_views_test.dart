import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/app/app_shell.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/hosts/ui/hosts_screen.dart';

import 'harness.dart';

void main() {
  setUpAll(loadFonts);

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  AppScope app(WidgetTester t) => AppScope.of(t.element(find.byType(AppShell)));

  for (final device in <Device>[Device.phone, Device.desktop]) {
    // A phone's one button holds Sort too.
    final view = device == Device.phone ? 'Sort and View' : 'View';
    testWidgets('compact list ${device.name}', (tester) async {
      final scope = (await tester.runAsync(() => seededScope(grouped: true)))!;
      await shot(
        tester,
        'views_base',
        const AppShell(),
        scope: scope,
        device: device,
      );
      // The View menu, from the list itself.
      await tester.tap(find.byTooltip(view));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/views_menu_${device.name}.png'),
      );
      await tester.tap(find.text('Compact').last);
      await tester.pumpAndSettle();
      expect(app(tester).settings.hostLayout, HostLayout.dense);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/views_compact_${device.name}.png'),
      );

      // Groups off: one list, no headings.
      await tester.tap(find.byTooltip(view));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show Groups').last);
      await tester.pumpAndSettle();
      expect(app(tester).settings.showGroups, isFalse);
      expect(find.text('Work'), findsNothing);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/views_ungrouped_${device.name}.png'),
      );
      await done(tester);
    });
  }

  // A wide window, up to 4K at 100%: every view uses all of it.
  for (final device in <Device>[Device.wide, Device.uhd]) {
    for (final layout in <HostLayout>[
      HostLayout.grid,
      HostLayout.list,
      HostLayout.dense,
    ]) {
      testWidgets('${layout.name} ${device.name}', (tester) async {
        final scope = (await tester.runAsync(
          () => seededScope(grouped: true),
        ))!;
        await shot(
          tester,
          'views_${layout.name}_${device.name}_base',
          const AppShell(),
          scope: scope,
          device: device,
          // Saving writes a file: real time, not the test's fake clock.
          then: (t) async {
            await t.runAsync(() => app(t).settings.setHostLayout(layout));
          },
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('shots/views_${layout.name}_${device.name}.png'),
        );
        await done(tester);
      });
    }
  }

  testWidgets('a host dragged onto a group heading moves there', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final scope = (await tester.runAsync(() => seededScope(grouped: true)))!;
    await shot(
      tester,
      'views_drag_base',
      const AppShell(),
      scope: scope,
      device: Device.desktop,
    );
    final hosts = app(tester).hosts;
    final msi = hosts.hosts.firstWhere((h) => h.label == 'Office Desktop');
    expect(msi.group, 'Home');
    final heading = find.descendant(
      of: find.byType(HostsScreen),
      matching: find.text('Work'),
    );
    final card = find.descendant(
      of: find.byType(HostsScreen),
      matching: find.text('Office Desktop'),
    );
    final gesture = await tester.startGesture(tester.getCenter(card));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(heading));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      hosts.hosts.firstWhere((h) => h.label == 'Office Desktop').group,
      'Work',
    );
    await done(tester);
    debugDefaultTargetPlatformOverride = null;
  });
}
