import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/notes/leave_note_dialog.dart';
import 'package:periscope/features/notes/notes_left.dart';
import 'package:periscope/l10n/l10n.dart';

import 'harness.dart';

/// Leave a Note's dialog and a computer page's Notes Left, light and dark,
/// at a phone's 390 and a desktop's 1280.

const String _host = 'DESK-OFFICE';

Future<void> _render(
  WidgetTester tester,
  String name,
  Size size,
  Brightness brightness,
  Widget child, {
  Future<void> Function()? then,
}) async {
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
      home: Scaffold(body: child),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  if (then != null) {
    await then();
    await tester.pump(const Duration(milliseconds: 300));
  }
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile(
      'shots/notes_${name}_${brightness.name}_${size.width.toInt()}.png',
    ),
  );
}

void main() {
  setUpAll(loadFonts);

  final sizes = <Size>[const Size(390, 844), const Size(1280, 800)];

  for (final brightness in Brightness.values) {
    for (final size in sizes) {
      testWidgets('dialog ${brightness.name} ${size.width}', (tester) async {
        await _render(
          tester,
          'dialog',
          size,
          brightness,
          Center(
            child: LeaveNoteDialog(host: _host, leave: (_) async => null),
          ),
        );
      });

      testWidgets('dialog, written, ${brightness.name} ${size.width}', (
        tester,
      ) async {
        await _render(
          tester,
          'dialog_written',
          size,
          brightness,
          Center(
            child: LeaveNoteDialog(host: _host, leave: (_) async => null),
          ),
          then: () => tester.enterText(
            find.byType(TextField),
            'Updates are done. Restart when you can, it takes about 5 '
            'minutes.\nSam',
          ),
        );
      });

      testWidgets('dialog, too long, older agent, ${brightness.name} ${size.width}', (
        tester,
      ) async {
        await _render(
          tester,
          'dialog_long',
          size,
          brightness,
          Center(
            child: LeaveNoteDialog(
              host: _host,
              gapKey: 'noteUpdateAgent',
              leave: (_) async => null,
            ),
          ),
          then: () => tester.enterText(find.byType(TextField), 'x' * 2010),
        );
        expect(find.text('A note can be up to 2000 characters.'), findsOneWidget);
        expect(find.text('2010 / 2000'), findsOneWidget);
      });

      testWidgets('notes left ${brightness.name} ${size.width}', (tester) async {
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        await _render(
          tester,
          'list',
          size,
          brightness,
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: NotesLeftList(
              host: _host,
              onDelete: (_) {},
              notes: <Map<String, Object?>>[
                <String, Object?>{
                  'id': 3,
                  'from': 'Sam Rivera',
                  'mine': true,
                  'text': 'Back at 3. The printer is fixed, try it.',
                  'created': now - 120,
                  'delivered_at': null,
                  'read_at': null,
                  'can_delete': true,
                },
                <String, Object?>{
                  'id': 2,
                  'from': 'Mia Chen',
                  'mine': false,
                  'text':
                      'Updates are done. Restart when you can, it takes about '
                      '5 minutes. If Outlook asks for your password again, '
                      'call me and I will reset it from here.',
                  'created': now - 1500,
                  'delivered_at': now - 1400,
                  'read_at': null,
                  'can_delete': true,
                },
                <String, Object?>{
                  'id': 1,
                  'from': 'Sam Rivera',
                  'mine': true,
                  'text': 'New VPN is set up, the icon is by the clock.',
                  'created': now - 3 * 3600,
                  'delivered_at': now - 3 * 3600,
                  'read_at': now - 2 * 3600,
                  'can_delete': false,
                },
              ],
            ),
          ),
        );
      });
    }
  }

  testWidgets('notes left: nothing shown with no notes', (tester) async {
    await _render(
      tester,
      'list_empty',
      const Size(390, 844),
      Brightness.light,
      NotesLeftList(host: _host, onDelete: (_) {}, notes: const []),
    );
    expect(find.text('Notes Left'), findsNothing);
  });
}
