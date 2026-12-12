import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_shell.dart';
import 'package:periscope/core/widgets/window_frame.dart';

import 'harness.dart';

/// Periscope's own title bar over the app, as a computer shows it.
void main() {
  setUpAll(loadFonts);

  for (final brightness in Brightness.values) {
    testWidgets('window frame ${brightness.name}', (tester) async {
      final scope = (await tester.runAsync(seededScope))!;
      await shot(
        tester,
        'window_frame',
        const WindowFrame(child: AppShell()),
        scope: scope,
        device: Device.desktop,
        brightness: brightness,
        // The name in the middle of the bar, wherever the sidebar is (open,
        // it carries the name too, below the bar).
        then: (t) async {
          final names = find.text('Periscope');
          final inBar = <Offset>[
            for (var i = 0; i < names.evaluate().length; i++)
              t.getCenter(names.at(i)),
          ].where((c) => c.dy < windowBarHeight);
          expect(inBar, hasLength(1));
          expect(
            inBar.single.dx,
            closeTo(Device.desktop.logical.width / 2, 40),
          );
        },
      );
    });
  }
}
