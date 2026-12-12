import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_shell.dart';
import 'package:periscope/core/widgets/page_parts.dart';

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
    'Connections',
    'Wake',
    'Remote Desktop',
    'Terminal',
    'Touch and Input',
    'This Computer',
    'Security',
    'Backup and Import',
    'Support',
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
      // Settings, from the menu under you at the sidebar's foot.
      await tester.tap(_settings());
      await tester.pumpAndSettle();
      await tester.tap(_menuSettings());
      await tester.pumpAndSettle();
      for (final section in sections) {
        await _reveal(tester, find.text(section).first);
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

  // The other pages: pushed over the app, each at every size.
  final pages = <String, List<Finder Function()>>{
    // The page's Wake: an icon on a phone, labeled where there's room.
    'wake': <Finder Function()>[
      () {
        Finder header(Finder f) =>
            find.descendant(of: find.byType(PageHeader), matching: f);
        final icon = header(find.byTooltip('Wake'));
        return icon.evaluate().isNotEmpty
            ? icon.first
            : header(find.text('Wake')).first;
      },
    ],
    // In Add's choices, beside adding a computer or a host.
    'find': <Finder Function()>[
      () => find.byTooltip('Add').evaluate().isNotEmpty
          ? find.byTooltip('Add').first
          : find.text('Add').first,
      () => find.text('Find on This Network').last,
    ],
    'keys': <Finder Function()>[
      () => _settings(),
      // Under you, at the sidebar's foot: its menu's Settings.
      () => _menuSettings(),
      () => find.text('Security').first,
      () => find.text('SSH Keys').last,
    ],
    'trusted': <Finder Function()>[
      () => _settings(),
      // Under you, at the sidebar's foot: its menu's Settings.
      () => _menuSettings(),
      () => find.text('Security').first,
      () => find.text('Trusted Servers').last,
    ],
    'diagnostics': <Finder Function()>[
      () => _settings(),
      // Under you, at the sidebar's foot: its menu's Settings.
      () => _menuSettings(),
      () => find.text('About').first,
      () => find.text('Diagnostics').last,
    ],
    'files': <Finder Function()>[
      () => find.byTooltip('Files').evaluate().isNotEmpty
          ? find.byTooltip('Files').first
          : find.text('Files').first,
    ],
    'sessions': <Finder Function()>[
      () => find.byTooltip('Sessions').evaluate().isNotEmpty
          ? find.byTooltip('Sessions').first
          : find.text('Sessions').first,
    ],
  };
  for (final device in <Device>[
    Device.phone,
    Device.fold,
    Device.wide,
    Device.uhd,
  ]) {
    for (final MapEntry(key: page, value: taps) in pages.entries) {
      // A phone reaches Settings' own pages through pages of their own,
      // one column as ever; the wider sizes are the ones that change.
      final throughSettings = taps.length > 1 && page != 'find';
      if (device == Device.phone && throughSettings) continue;
      testWidgets('$page ${device.name}', (tester) async {
        final scope = (await tester.runAsync(seededScope))!;
        await shot(
          tester,
          'adaptive_base',
          const AppShell(),
          scope: scope,
          device: device,
        );
        for (final tap in taps) {
          final target = tap();
          await _reveal(tester, target);
          await tester.ensureVisible(target);
          await tester.pump();
          await tester.tap(target);
          // Pages that load from disk need real time, not the test's clock.
          await tester.pump();
          for (var i = 0; i < 6; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 200)),
            );
            await tester.pump(const Duration(milliseconds: 400));
          }
        }
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('shots/adaptive_${page}_${device.name}.png'),
        );
        await done(tester);
      });
    }
  }
}

/// Scrolls Settings' list of sections until [target] is built: on a short
/// window the last ones (Support, About) are below its end.
Future<void> _reveal(WidgetTester tester, Finder target) async {
  // A `.first` finder throws, rather than finding nothing, before it's built.
  bool built() {
    try {
      return target.evaluate().isNotEmpty;
    } on StateError {
      return false;
    }
  }

  final list = find.ancestor(
    of: find.text('Connections'),
    matching: find.byType(Scrollable),
  );
  for (var i = 0; i < 30 && !built() && list.evaluate().isNotEmpty; i++) {
    await tester.drag(list.first, const Offset(0, -200));
    await tester.pump();
  }
}

/// You, at the sidebar's foot: a slim sidebar names it in a tooltip.
Finder _settings() => find.byTooltip('You').evaluate().isNotEmpty
    ? find.byTooltip('You').first
    : find.text('You').first;

/// Settings in the menu under you.
Finder _menuSettings() => find.widgetWithText(MenuItemButton, 'Settings');
