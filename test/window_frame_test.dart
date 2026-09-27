import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/widgets/window_frame.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  // Where the app puts it: MaterialApp's builder, above the Navigator and
  // its Overlay. A tooltip there failed to build and took the bar with it,
  // leaving a gray strip with the buttons in the wrong place.
  testWidgets('builds above the Navigator, buttons at the top right', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => WindowFrame(child: child!),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    );
    await t.pump();
    expect(t.takeException(), isNull);

    final close = t.getRect(find.bySemanticsLabel('Close'));
    final minimize = t.getRect(find.bySemanticsLabel('Minimize'));
    expect(close.right, 1280, reason: 'close is the last thing on the right');
    expect(close.top, 0);
    expect(minimize.left, greaterThan(1280 - 3 * 46 - 1));
    // The app starts below the bar.
    final body = t.getRect(find.byType(Scaffold));
    expect(body.top, 0);
    expect(
      MediaQuery.of(t.element(find.byType(Scaffold))).padding.top,
      windowBarHeight,
    );
  });
}
