import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/forward/forward_logic.dart';
import 'package:periscope/features/forward/forward_sheet.dart';
import 'package:periscope/l10n/l10n.dart';

import '../test/forward_sheet_test.dart' show FakeForwards, MemoryRecents;
import 'harness.dart';

/// Port Forwarding's sheet (a phone's 390, from the bottom) and dialog (a
/// desktop's 1280), light and dark: forwards going, one stopped, Recent, and
/// a computer that doesn't allow it.

Future<void> _render(
  WidgetTester tester,
  String name,
  Size size,
  Brightness brightness, {
  String? verdict = 'lan',
  List<ForwardRow>? rows,
}) async {
  final phone = size.width < 520;
  tester.view.physicalSize = size * (phone ? 2 : 1);
  tester.view.devicePixelRatio = phone ? 2 : 1;
  addTearDown(tester.view.reset);
  final backend = FakeForwards(
    rows ??
        <ForwardRow>[
          const ForwardRow(id: 1, local: 8080, host: 'localhost', port: 8080, connections: 6, sent: 18432, received: 52428800),
          const ForwardRow(id: 2, local: 15432, host: 'localhost', port: 5432),
          const ForwardRow(id: 3, local: 8443, host: '192.0.2.20', port: 443, stopped: 'ended'),
        ],
  );
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildTheme(brightness),
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showPortForwarding(
                context,
                backend: backend,
                host: 'DESK-OFFICE',
                computer: 'c1',
                verdict: verdict,
                recents: MemoryRecents(<RecentForward>[
                  const RecentForward(host: 'localhost', port: 3000),
                  const RecentForward(host: 'nas.example.com', port: 5000),
                ]),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('shots/forward_${name}_${brightness.name}_${size.width.toInt()}.png'),
  );
  await tester.pumpWidget(const SizedBox());
}

void main() {
  setUpAll(loadFonts);

  final sizes = <Size>[const Size(390, 844), const Size(1280, 800)];
  for (final brightness in Brightness.values) {
    for (final size in sizes) {
      testWidgets('forwards ${brightness.name} ${size.width}', (tester) async {
        await _render(tester, 'list', size, brightness);
      });
      testWidgets('empty, this computer only, ${brightness.name} ${size.width}', (tester) async {
        await _render(tester, 'empty', size, brightness, verdict: 'local', rows: <ForwardRow>[]);
      });
      testWidgets('not allowed ${brightness.name} ${size.width}', (tester) async {
        await _render(tester, 'off', size, brightness, verdict: 'off', rows: <ForwardRow>[]);
      });
    }
  }
}
