import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/core/widgets/ps_select.dart';
import 'package:periscope/core/widgets/settings_widgets.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';

import 'harness.dart';

/// The app's dropdowns, open: a form field's and a setting's row, the
/// menu raised and rounded with the current choice ticked, as the web
/// console's Select.
void main() {
  setUpAll(loadFonts);

  for (final b in Brightness.values) {
    testWidgets('select ${b.name}', (tester) async {
      tester.view.physicalSize = const Size(1080, 1500);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      var access = 'unattended';
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(b),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ListView(
                padding: const EdgeInsets.all(Tk.s4),
                children: <Widget>[
                  SettingsGroup(
                    children: <Widget>[
                      SettingsRow(
                        icon: Icons.door_front_door_outlined,
                        title: 'Connecting',
                        subtitle: 'Nobody needs to be there.',
                        below: PsSelect<String>(
                          inline: true,
                          label: 'Connecting',
                          value: access,
                          options: const <(String, String)>[
                            ('unattended', 'Connect Right Away'),
                            ('ask', 'Ask Every Time'),
                          ],
                          onChanged: (v) => setState(() => access = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Tk.s4),
                  PsSelect<int>(
                    value: 60,
                    decoration: const InputDecoration(labelText: 'Works For'),
                    options: const <(int, String)>[
                      (15, '15 minutes'),
                      (60, '1 hour'),
                      (480, '8 hours'),
                      (1440, '1 day'),
                      (10080, '7 days'),
                    ],
                    onChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('1 hour'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/select_${b.name}.png'),
      );
    });
  }
}
