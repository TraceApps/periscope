// Privacy Mode in a session (next4-design.html section 3; the browser
// viewer's the same): More's row (checked while on, off with why where
// it isn't offered), the Private chip beside the computer's name (icon
// only on a phone, a tap turns it off), and the first-time confirm.
// PRIVACY_SHOTS=dir writes each as a PNG, with the real fonts, to look at.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/power/restart_wait.dart';
import 'package:periscope/features/session/privacy_chip.dart';
import 'package:periscope/features/session/privacy_logic.dart';
import 'package:periscope/features/session/remote_session_screen.dart';
import 'package:periscope/features/session/widgets/session_overlay.dart';
import 'package:periscope/l10n/l10n.dart';

final _shots = Platform.environment['PRIVACY_SHOTS'];

Future<void> _fonts() async {
  for (final (family, files) in <(String, List<String>)>[
    ('Atkinson Hyperlegible Next', <String>['AtkinsonHyperlegibleNext-Regular', 'AtkinsonHyperlegibleNext-SemiBold', 'AtkinsonHyperlegibleNext-Bold']),
    ('PhosphorRegular', <String>['Phosphor']),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(Future<ByteData>.value(ByteData.sublistView(File('assets/fonts/$f.ttf').readAsBytesSync())));
    }
    await loader.load();
  }
}

Widget _app(Widget child, {Brightness b = Brightness.dark}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: buildTheme(b),
  // The whole app is shot, dialogs and menus on their own routes too.
  builder: (context, nav) => RepaintBoundary(key: const ValueKey<String>('shot'), child: nav),
  home: Scaffold(body: child),
);

Future<void> _shot(WidgetTester t, String name) async {
  final dir = _shots;
  if (dir == null) return;
  await t.runAsync(() async {
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey<String>('shot')));
    final image = await boundary.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(dir).createSync(recursive: true);
    File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _size(WidgetTester t, Size s) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

/// The bar as a session shows it: the computer's name, its chips, a few
/// buttons and More.
Widget _bar({required bool safe, required bool private, VoidCallback? onPrivate}) => Builder(
  builder: (context) => SessionToolbar(
    hostLabel: 'DESK-OFFICE',
    live: true,
    badge: switch ((safe, private)) {
      (true, true) => Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
        const SafeModeChip(host: 'DESK-OFFICE'),
        const SizedBox(width: 4),
        PrivacyChip(host: 'DESK-OFFICE', onTap: onPrivate),
      ]),
      (false, true) => PrivacyChip(host: 'DESK-OFFICE', onTap: onPrivate),
      _ => null,
    },
    actions: <Widget>[
      IconButton(onPressed: () {}, icon: const Icon(PsIcons.cellSignalHigh)),
      IconButton(onPressed: () {}, icon: const Icon(PsIcons.chatCircle)),
      IconButton(onPressed: () {}, icon: const Icon(PsIcons.dotsThreeVertical)),
    ],
  ),
);

/// More's input group with Privacy Mode as [menu] has it.
List<List<({IconData icon, String label, bool checked, bool enabled, String? note})>> _rows(AppLocalizations l, PrivacyMenu menu) => <List<({IconData icon, String label, bool checked, bool enabled, String? note})>>[
  <({IconData icon, String label, bool checked, bool enabled, String? note})>[
    (icon: PsIcons.eyeglasses, label: l.sessionViewOnly, checked: false, enabled: true, note: null),
    (icon: PsIcons.control, label: l.sessionCtrlAltDel, checked: false, enabled: true, note: null),
    (icon: PsIcons.handPalm, label: l.sessionBlockInput, checked: false, enabled: true, note: null),
    if (menu.show)
      (
        icon: PsIcons.detective,
        label: l.sessionPrivacyMode,
        checked: menu.checked,
        enabled: menu.enabled,
        note: menu.why == null ? null : privacyWhyText(l, menu.why, 'DESK-OFFICE'),
      ),
    (icon: PsIcons.lockKey, label: l.sessionLockOnLeave, checked: false, enabled: true, note: null),
  ],
];

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  setUpAll(_fonts);

  PrivacyMenu menu({bool on = false, bool privacy = true, String? why}) => privacyMenu(agent: true, phone: false, viewOnly: false, on: on, privacy: privacy, privacyWhy: why);

  for (final (name, m) in <(String, PrivacyMenu)>[
    ('off', menu()),
    ('on', menu(on: true)),
    ('why', menu(privacy: false, why: 'service')),
  ]) {
    for (final phone in <bool>[false, true]) {
      testWidgets('More: Privacy Mode $name${phone ? ' on a phone' : ''}', (t) async {
        await _size(t, phone ? const Size(390, 640) : const Size(1440, 500));
        var picked = -1;
        await t.pumpWidget(_app(SizedBox.expand(child: 
          phone
              ? moreRowsPreview(_rows(l, m), sheet: true, onPick: (i) => picked = i)
              : Align(alignment: Alignment.topRight, child: Padding(padding: const EdgeInsets.all(16), child: moreRowsPreview(_rows(l, m), onPick: (i) => picked = i))),
        )));
        await t.pumpAndSettle();
        final row = find.text(l.sessionPrivacyMode);
        expect(row, findsOneWidget);
        // Checked only while on.
        expect(find.byIcon(PsIcons.check), m.checked ? findsOneWidget : findsNothing);
        await _shot(t, 'more-${phone ? 390 : 1440}-$name');
        if (m.why != null) {
          expect(find.text(l.privacyWhyService('DESK-OFFICE')), findsOneWidget);
          await t.tap(row, warnIfMissed: false);
          expect(picked, -1, reason: 'not offered: nothing picked');
        } else {
          await t.tap(row);
          expect(picked, isNot(-1));
        }
      });
    }
  }

  for (final width in <double>[1440, 390]) {
    testWidgets('the Private chip at $width px: words when there is room, a tap turns it off', (t) async {
      await _size(t, Size(width, 120));
      var off = 0;
      await t.pumpWidget(_app(SizedBox.expand(child: 
        Align(alignment: Alignment.topCenter, child: _bar(safe: false, private: true, onPrivate: () => off++)),
      )));
      await t.pumpAndSettle();
      final chip = find.byType(PrivacyChip);
      expect(chip, findsOneWidget);
      expect(find.text(l.privacyChip), width < 520 ? findsNothing : findsOneWidget);
      expect(find.byTooltip(l.privacyChipTip('DESK-OFFICE')), findsOneWidget);
      await _shot(t, 'bar-${width.toInt()}-private');
      await t.tap(chip);
      expect(off, 1);
    });
  }

  testWidgets('Safe Mode and Private together', (t) async {
    await _size(t, const Size(1440, 120));
    await t.pumpWidget(_app(SizedBox.expand(
      child: Align(alignment: Alignment.topCenter, child: _bar(safe: true, private: true)),
    )));
    await t.pumpAndSettle();
    expect(find.byType(SafeModeChip), findsOneWidget);
    expect(find.byType(PrivacyChip), findsOneWidget);
    await _shot(t, 'bar-1440-safe-private');
  });

  for (final width in <double>[1440, 390]) {
    testWidgets('the first-time confirm at $width px: what they see, Cancel first, Turn On last', (t) async {
      await _size(t, Size(width, 700));
      bool? answer;
      await t.pumpWidget(_app(SizedBox.expand(child: 
        Builder(builder: (context) => Center(child: TextButton(onPressed: () async => answer = await confirmPrivacy(context, host: 'DESK-OFFICE', name: 'Jodie Rivera'), child: const Text('go')))),
      )));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.text(l.privacyConfirmTitle), findsOneWidget);
      expect(find.text(l.privacyConfirmBody('DESK-OFFICE', 'Jodie Rivera')), findsOneWidget);
      final cancel = t.getTopLeft(find.text(l.commonCancel));
      final ok = t.getTopLeft(find.text(l.privacyConfirmOk));
      expect(cancel.dx < ok.dx || cancel.dy < ok.dy, isTrue, reason: 'Cancel first');
      await _shot(t, 'confirm-${width.toInt()}');
      await t.tap(find.text(l.privacyConfirmOk));
      await t.pumpAndSettle();
      expect(answer, isTrue);
    });
  }
}
