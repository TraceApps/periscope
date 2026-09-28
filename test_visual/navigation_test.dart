import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/app/app_shell.dart';
import 'package:periscope/app/sidebar.dart';

import 'harness.dart';

void main() {
  setUpAll(loadFonts);

  AppScope app(WidgetTester t) => AppScope.of(t.element(find.byType(AppShell)));

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
  }

  for (final device in <Device>[Device.fold, Device.wide]) {
    testWidgets('the sidebar opens out and back ${device.name}', (t) async {
      final scope = (await t.runAsync(seededScope))!;
      await shot(t, 'nav_rail', const AppShell(), scope: scope, device: device);
      // Two favorites, to show under the places.
      final hosts = app(t).hosts;
      for (final label in <String>['Office Desktop', 'Mini PC']) {
        final h = hosts.hosts.firstWhere((h) => h.label == label);
        await t.runAsync(() => hosts.update(h.copyWith(favorite: true)));
      }
      await t.tap(find.byTooltip('Expand Sidebar'));
      await settle(t);
      expect(find.byType(Sidebar), findsOneWidget);
      expect(app(t).settings.sidebarExpanded, isTrue);
      expect(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.text('Office Desktop'),
        ),
        findsOneWidget,
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/nav_sidebar_${device.name}.png'),
      );
      await t.tap(find.byTooltip('Collapse Sidebar'));
      await settle(t);
      expect(find.byType(Sidebar), findsNothing);
      expect(find.byType(NavigationRail), findsOneWidget);
      await done(t);
    });
  }

  testWidgets("a phone's bottom bar goes as the list scrolls down", (t) async {
    final scope = (await t.runAsync(seededScope))!;
    await shot(
      t,
      'nav_bar',
      const AppShell(),
      scope: scope,
      device: Device.phone,
    );
    double barTop() => t.getRect(find.byType(NavigationBar)).top;
    final shown = barTop();
    // A long list to scroll: a few more hosts.
    final hosts = app(t).hosts;
    for (var i = 0; i < 8; i++) {
      await t.runAsync(
        () => hosts.add(
          label: 'Spare $i',
          address: '10.9.0.$i',
          protocol: hosts.hosts.first.protocol,
          port: 3389,
        ),
      );
    }
    await settle(t);
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -300));
    await settle(t);
    expect(barTop(), greaterThan(shown), reason: 'hidden below the screen');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/nav_bar_hidden_phone.png'),
    );
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, 120));
    await settle(t);
    expect(barTop(), shown, reason: 'back on scrolling up');
    await done(t);
  });
}
