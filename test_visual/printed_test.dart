import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/session/widgets/printed_card.dart';
import 'package:periscope/l10n/l10n.dart';

import 'harness.dart';

/// Remote Printing's card over a session's picture (a phone's 390, as on
/// Android: Save, Open, Print; and a desktop's 1280: Save, Print, which
/// opens the PDF app), light and dark: one printout with its pages, and one
/// with more waiting behind it.

Future<void> _render(WidgetTester tester, String name, Size size, Brightness brightness, {int waiting = 0, int? pages = 3}) async {
  final phone = size.width < 520;
  tester.view.physicalSize = size * (phone ? 2 : 1);
  tester.view.devicePixelRatio = phone ? 2 : 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildTheme(brightness),
      home: Scaffold(
        backgroundColor: const Color(0xFF2B4A6F),
        body: Stack(
          children: <Widget>[
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Center(
                child: PrintedCard(
                  hostLabel: 'DESK-OFFICE',
                  printout: Printout(name: 'Quarterly Report 2026.pdf', pages: pages, pdf: Uint8List(1258291)),
                  waiting: waiting,
                  onPrint: () {},
                  // A phone's card (Android) opens and prints; a desktop's
                  // Print opens the PDF app.
                  onOpen: phone ? () {} : null,
                  printTooltip: phone ? null : 'Opens it in your PDF app, to print it.',
                  onSave: () {},
                  onDismiss: () {},
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('shots/printed_${name}_${brightness.name}_${size.width.toInt()}.png'),
  );
}

void main() {
  setUpAll(loadFonts);
  final sizes = <Size>[const Size(390, 844), const Size(1280, 800)];
  for (final brightness in Brightness.values) {
    for (final size in sizes) {
      testWidgets('one printout ${brightness.name} ${size.width}', (tester) async {
        await _render(tester, 'one', size, brightness);
      });
      testWidgets('more waiting ${brightness.name} ${size.width}', (tester) async {
        await _render(tester, 'more', size, brightness, waiting: 2, pages: null);
      });
    }
  }
}
