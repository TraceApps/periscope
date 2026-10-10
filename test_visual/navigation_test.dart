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
      // Always there, slim; the computers headed with their own name.
      expect(t.getSize(find.byType(NavSidebar)).width, sidebarSlimWidth);
      expect(find.text('Computers'), findsWidgets);
      await t.tap(find.byTooltip('Expand Sidebar'));
      await settle(t);
      expect(t.getSize(find.byType(NavSidebar)).width, sidebarWideWidth);
      expect(app(t).settings.sidebarExpanded, isTrue);
      // Open, it carries Periscope's icon and name.
      expect(
        find.descendant(
          of: find.byType(NavSidebar),
          matching: find.text('Periscope'),
        ),
        findsOneWidget,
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

  testWidgets("a phone's four tabs, You last", (t) async {
    final scope = (await t.runAsync(seededScope))!;
    await shot(
      t,
      'nav_you_base',
      const AppShell(),
      scope: scope,
      device: Device.phone,
    );
    // No drawer: the places a phone's tabs leave out are under You.
    expect(find.byTooltip('Open Menu'), findsNothing);
    expect(find.byType(NavSidebar), findsNothing);
    final bar = find.byType(NavigationBar);
    for (final label in <String>['Computers', 'Sessions', 'Files', 'You']) {
      expect(
        find.descendant(of: bar, matching: find.text(label)),
        findsOneWidget,
      );
    }
    await t.tap(find.descendant(of: bar, matching: find.text('You')));
    await settle(t);
    expect(find.text('Sign In to a Server'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/nav_you_phone.png'),
    );
    // Settings, from You, and back to You.
    await t.tap(find.text('Settings').first);
    await settle(t);
    expect(find.text('Appearance'), findsWidgets);
    await t.tap(find.byType(BackButton).hitTestable());
    await settle(t);
    expect(find.text('Sign In to a Server'), findsOneWidget);
    // The system's back goes there too.
    await t.tap(find.text('Settings').hitTestable().first);
    await settle(t);
    expect(find.byType(BackButton).hitTestable(), findsOneWidget);
    // The system's back, as Android's gesture sends it.
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Sign In to a Server'), findsOneWidget);
    expect(find.byType(BackButton).hitTestable(), findsNothing);
    await done(t);
  });
}
