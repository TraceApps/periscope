import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/session/widgets/session_overlay.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  // A red picture, as the last picture of a computer with a bright desktop.
  final red = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAAEElEQVR4nGP4z8AARwzEcQCukw/x0F8jngAAAABJRU5ErkJggg==',
  );

  // The blurred last picture behind Connecting stays inside the session's
  // area: unclipped, a blur paints about three sigmas past its edges, and
  // the picture's colors lay over the tab bar and the sidebar.
  for (final retrying in <bool>[false, true]) {
    testWidgets('the last picture stays inside the overlay '
        '(${retrying ? 'reconnecting' : 'connecting'})', (t) async {
      final boundary = GlobalKey();
      await t.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: RepaintBoundary(
            key: boundary,
            child: ColoredBox(
              color: Colors.white,
              child: Padding(
                padding: const EdgeInsets.all(150),
                child: SessionStateOverlay(
                  stage: retrying
                      ? SessionStage.reconnecting
                      : SessionStage.connecting,
                  hostLabel: 'Test',
                  endpoint: '192.0.2.10:28740',
                  detail: '',
                  retrying: retrying,
                  backdrop: red,
                  onReconnect: () {},
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await t.runAsync(() async {
        await precacheImage(
          MemoryImage(red),
          t.element(find.byType(SessionStateOverlay)),
        );
      });
      await t.pump();
      final pixels = await t.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage();
        final data = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        return (image.width, data!);
      });
      final (width, data) = pixels!;
      // Just outside the overlay, on each side.
      for (final (x, y) in <(int, int)>[
        (140, 450),
        (760, 450),
        (450, 140),
        (450, 760),
      ]) {
        final i = (y * width + x) * 4;
        final rgba = <int>[
          for (var k = 0; k < 4; k++) data.getUint8(i + k),
        ];
        expect(rgba, <int>[255, 255, 255, 255], reason: 'at $x,$y');
      }
    });
  }
}
