import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/features/settings/settings_screen.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';

/// The accents offered and the Custom Accent dialog, as the web console's
/// (accents.g.js from the same tokens.json, CustomColorDialog.svelte).
void main() {
  final l = lookupAppLocalizations(const Locale('en'));

  test("every preset has its name, Periscope's own first", () {
    final names = <String>[
      for (final (name, _) in PsColors.accentPresetNames) accentName(l, name),
    ];
    expect(names.first, 'Brass');
    expect(
      names,
      containsAll(<String>[
        'Mint',
        'Blue',
        'Red',
        'Purple',
        'Orange',
        'Teal',
        'Pink',
        'Yellow',
        'Indigo',
        'Lime',
        'Rose',
        'Cyan',
        'Graphite',
      ]),
    );
  });

  testWidgets('a color typed as hex or RGB, kept in step with each other', (
    tester,
  ) async {
    Color? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showDialog<Color>(
              context: context,
              builder: (_) =>
                  const CustomColorDialog(initial: Color(0xFFE2B451)),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.at(0)).controller!.text, '#E2B451');
    await tester.enterText(fields.at(0), '#4fc3f7');
    await tester.pump();
    expect(find.text('#4FC3F7'), findsWidgets);
    expect(
      <String>[
        for (var i = 1; i <= 3; i++)
          tester.widget<TextField>(fields.at(i)).controller!.text,
      ],
      <String>['79', '195', '247'],
    );
    await tester.enterText(fields.at(1), '255');
    await tester.pump();
    expect(tester.widget<TextField>(fields.at(0)).controller!.text, '#FFC3F7');
    await tester.tap(find.text('Use Color'));
    await tester.pumpAndSettle();
    expect(picked?.toARGB32(), 0xFFFFC3F7);
  });
}
