// The accent swatches from the keyboard, as the web console's radio group:
// each is reached with Tab, chosen with Enter, and ringed while focused.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/features/settings/settings_screen.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('periscope-accent'));
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('Tab reaches a swatch and Enter picks it', (tester) async {
    final settings = SettingsStore(directoryOverride: dir);
    await tester.runAsync(settings.load);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: settings,
            builder: (_, _) => AccentPicker(settings: settings),
          ),
        ),
      ),
    );
    final wells = find.descendant(of: find.byType(AccentPicker), matching: find.byType(InkWell));
    expect(wells, findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final focused = FocusManager.instance.primaryFocus!.context!.widget;
    expect(find.descendant(of: wells.at(1), matching: find.byWidget(focused)), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(settings.accent?.toARGB32(), PsColors.accentPresets[1].toARGB32());
  });
}
