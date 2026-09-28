import 'dart:async';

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
      // Always there, slim; the host list headed with its own name.
      expect(t.getSize(find.byType(NavSidebar)).width, sidebarSlimWidth);
      expect(find.text('Hosts'), findsWidgets);
      await t.tap(find.byTooltip('Expand Sidebar'));
      await settle(t);
      expect(t.getSize(find.byType(NavSidebar)).width, sidebarWideWidth);
      expect(app(t).settings.sidebarExpanded, isTrue);
      // A computer's title bar has the name, in the middle: the sidebar
      // doesn't repeat it.
      expect(
        find.descendant(
          of: find.byType(NavSidebar),
          matching: find.text('Periscope'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(NavSidebar),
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
      expect(t.getSize(find.byType(NavSidebar)).width, sidebarSlimWidth);
      // The setting and the button are the same thing.
      // (Not awaited, as the app doesn't: the save finishes in its own time.)
      unawaited(app(t).settings.setSidebarExpanded(true));
      await settle(t);
      expect(t.getSize(find.byType(NavSidebar)).width, sidebarWideWidth);
      unawaited(app(t).settings.setSidebarExpanded(false));
      await settle(t);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/nav_slim_${device.name}.png'),
      );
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

  testWidgets("a phone's menu opens the sidebar as a drawer", (t) async {
    final scope = (await t.runAsync(seededScope))!;
    await shot(
      t,
      'nav_drawer_base',
      const AppShell(),
      scope: scope,
      device: Device.phone,
    );
    final hosts = app(t).hosts;
    final msi = hosts.hosts.firstWhere((h) => h.label == 'Office Desktop');
    await t.runAsync(() => hosts.update(msi.copyWith(favorite: true)));
    await settle(t);
    await t.tap(find.byTooltip('Open Menu').first);
    await settle(t);
    expect(find.byType(NavSidebar), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NavSidebar),
        matching: find.text('Periscope'),
      ),
      findsOneWidget,
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/nav_drawer_phone.png'),
    );
    // A pick goes there and puts the drawer away.
    await t.tap(
      find.descendant(
        of: find.byType(NavSidebar),
        matching: find.text('Settings'),
      ),
    );
    await settle(t);
    expect(find.byType(NavSidebar), findsNothing);
    expect(find.text('Appearance'), findsWidgets);

    // The bottom bar, off: the menu alone, as in Fathom.
    expect(find.byType(NavigationBar), findsOneWidget);
    await t.runAsync(() => app(t).settings.setShowBottomBar(false));
    await settle(t);
    expect(find.byType(NavigationBar), findsNothing);
    await done(t);
  });
}
