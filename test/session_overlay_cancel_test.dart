import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/session/widgets/session_overlay.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  // Cancel while it reconnects gives up and leaves the session ended with
  // Reconnect, as the browser viewer and the web console do; it doesn't
  // close the session.
  testWidgets('Cancel while reconnecting stops retrying, not the session', (
    t,
  ) async {
    var stopped = 0;
    var closed = 0;
    await t.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: SessionStateOverlay(
            stage: SessionStage.reconnecting,
            hostLabel: 'Test',
            endpoint: '192.0.2.10:28740',
            detail: 'Connection lost. Reconnecting in 4 s (2 of 3)',
            retrying: true,
            onReconnect: () {},
            onClose: () => closed++,
            onStopRetrying: () => stopped++,
          ),
        ),
      ),
    );
    await t.tap(find.text('Cancel'));
    expect(stopped, 1);
    expect(closed, 0);
  });
}
