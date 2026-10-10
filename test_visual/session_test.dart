import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/model/host_os.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/session/input/modifier_latch.dart';
import 'package:periscope/features/session/view/desktop_view.dart';
import 'package:periscope/features/session/widgets/desktop_minimap.dart';
import 'package:periscope/features/session/widgets/magnifier_loupe.dart';
import 'package:periscope/features/session/widgets/stats_overlay.dart';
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
  device.apply(tester);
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

  for (final device in Device.common) {
    testWidgets('connecting ${device.name}', (tester) async {
      final png = (await tester.runAsync(
        () => PreviewStore.encodePng(320, 180, fakeDesktop(320, 180, 215)),
      ))!;
      await _render(
        tester,
        'connecting',
        SessionStateOverlay(
          backdrop: png,
          os: HostOs(
            id: 'arch',
            name: 'Arch Linux',
            source: OsSource.ssh,
            checked: DateTime(2026),
          ),
          stage: SessionStage.signingIn,
          hostLabel: 'Office Desktop',
          endpoint: '198.51.100.159:33892',
          detail: '',
          onReconnect: () {},
          onClose: () {},
        ),
        device: device,
        precache: MemoryImage(png),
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
          detail: "198.51.100.159:33892 didn't answer. It may be asleep, off, or on a network this device can't reach.",
          technical: 'could not connect to 198.51.100.159:33892: Connection timed out (os error 110)',
          onWakeAndConnect: () {},
          neverConnected: true,
          onReconnect: () {},
          onClose: () {},
          onEdit: () {},
        ),
        device: device,
      );
    });

    testWidgets('retrying ${device.name}', (tester) async {
      final png = (await tester.runAsync(
        () => PreviewStore.encodePng(1280, 720, fakeDesktop(1280, 720, 215)),
      ))!;
      await _render(
        tester,
        'retrying',
        SessionStateOverlay(
          backdrop: png,
          stage: SessionStage.reconnecting,
          retrying: true,
          hostLabel: 'Office Desktop',
          endpoint: '198.51.100.159:33892',
          detail: 'Connection lost. Reconnecting in 4s (2 of 3)',
          onReconnect: () {},
          onClose: () {},
        ),
        device: device,
        precache: MemoryImage(png),
      );
    });

    testWidgets('filled ${device.name}', (tester) async {
      final png = (await tester.runAsync(
        () => PreviewStore.encodePng(1280, 720, fakeDesktop(1280, 720, 215)),
      ))!;
      final desktop = MemoryImage(png);
      await _render(
        tester,
        'filled',
        LayoutBuilder(
          builder: (context, box) {
            final view = DesktopView(
              remote: const Size(1280, 720),
              area: box.biggest,
            );
            if (view.fitWastesArea) view.setZoom(view.coverZoom);
            view.centerOn(const Offset(300, 250));
            final rect = view.contentRect;
            final finger = view.toScreen(const Offset(214, 112));
            Widget picture() => Image(image: desktop, fit: BoxFit.fill);
            return Stack(
              children: <Widget>[
                Positioned.fromRect(rect: rect, child: picture()),
                MagnifierLoupe(
                  desktop: picture(),
                  contentRect: rect,
                  at: finger,
                  area: box.biggest,
                  scale: view.scale,
                ),
                Positioned(
                  left: 12,
                  top: 76,
                  child: StatsOverlay(
                    history: StatsHistory()
                      ..value = <SessionStats>[
                        for (var i = 0; i < 30; i++)
                          SessionStats(
                            fps: 40 + 18 * ((i * 7) % 5) / 4,
                            kbps: 4200,
                            rttMs: 14,
                            codec: 'RemoteFX Progressive',
                            width: 1280,
                            height: 720,
                          ),
                      ],
                  ),
                ),
                Positioned(
                  right: 12,
                  top: 76,
                  child: DesktopMinimap(
                    desktop: picture(),
                    view: view,
                    maxWidth: box.maxWidth >= 600 ? 200 : 140,
                    onMove: (_) {},
                  ),
                ),
              ],
            );
          },
        ),
        device: device,
        precache: desktop,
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
                            icon: const Icon(PsIcons.mouse),
                          ),
                          IconButton(
                            onPressed: () {},
                            icon: const Icon(PsIcons.arrowsIn),
                          ),
                          IconButton(
                            onPressed: () {},
                            isSelected: true,
                            icon: const Icon(PsIcons.command),
                          ),
                          IconButton(
                            onPressed: () {},
                            icon: const Icon(PsIcons.dotsThreeVertical),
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
