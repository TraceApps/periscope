import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/session/input/modifier_latch.dart';
import 'package:periscope/features/session/widgets/key_bar.dart';
import 'package:periscope/features/session/widgets/session_overlay.dart';
import 'package:periscope/l10n/l10n.dart';

import 'harness.dart';

Future<void> _render(
  WidgetTester tester,
  String name,
  Widget body, {
  Device device = Device.phone,
  ImageProvider? precache,
}) async {
  tester.view.physicalSize = device.logical * device.dpr;
  tester.view.devicePixelRatio = device.dpr;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildTheme(Brightness.dark),
      home: Scaffold(backgroundColor: Colors.black, body: body),
    ),
  );
  // Images decode off the fake clock; wait for them for real, then paint.
  if (precache != null) {
    await tester.runAsync(
      () => precacheImage(precache, tester.element(find.byType(Scaffold))),
    );
  }
  await tester.pump(const Duration(milliseconds: 400));
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('shots/session_${name}_${device.name}.png'),
  );
}

void main() {
  setUpAll(loadFonts);

  for (final device in Device.values) {
    testWidgets('connecting ${device.name}', (tester) async {
      await _render(
        tester,
        'connecting',
        SessionStateOverlay(
          stage: SessionStage.signingIn,
          hostLabel: 'Office Desktop',
          endpoint: '198.51.100.159:33892',
          detail: '',
          onReconnect: () {},
          onClose: () {},
        ),
        device: device,
      );
    });

    testWidgets('ended ${device.name}', (tester) async {
      await _render(
        tester,
        'ended',
        SessionStateOverlay(
          stage: SessionStage.ended,
          hostLabel: 'Office Desktop',
          endpoint: '198.51.100.159:33892',
          detail: 'could not connect to 198.51.100.159:33892: Connection refused (os error 111)',
          onReconnect: () {},
          onClose: () {},
          onEdit: () {},
        ),
        device: device,
      );
    });

    testWidgets('live ${device.name}', (tester) async {
      final png = (await tester.runAsync(
        () => PreviewStore.encodePng(1280, 720, fakeDesktop(1280, 720, 215)),
      ))!;
      final desktop = MemoryImage(png);
      await _render(
        tester,
        'live',
        Column(
          children: <Widget>[
            Expanded(
              child: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: Image(image: desktop, fit: BoxFit.contain),
                  ),
                  Positioned(
                    top: 12,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: SessionToolbar(
                        hostLabel: 'Office Desktop',
                        live: true,
                        actions: <Widget>[
                          IconButton(
                            onPressed: () {},
                            icon: const Icon(Icons.mouse_outlined),
                          ),
                          IconButton(
                            onPressed: () {},
                            icon: const Icon(Icons.zoom_in_map_outlined),
                          ),
                          IconButton(
                            onPressed: () {},
                            icon: const Icon(Icons.keyboard_outlined),
                          ),
                          IconButton(
                            onPressed: () {},
                            isSelected: true,
                            icon: const Icon(Icons.keyboard_command_key),
                          ),
                          IconButton(
                            onPressed: () {},
                            icon: const Icon(Icons.more_vert),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            KeyBar(
              latch: ModifierLatch(),
              onKey: (_) {},
              onChord: (_, _) {},
              onToggleKeyboard: () {},
              keyboardVisible: false,
              metaLabel: 'Win',
            ),
          ],
        ),
        device: device,
        precache: desktop,
      );
    });
  }
}
