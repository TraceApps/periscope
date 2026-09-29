import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/widgets/trust_dialog.dart';
import 'package:periscope/features/lock/app_lock.dart';
import 'package:periscope/features/lock/lock_screen.dart';
import 'package:periscope/features/settings/settings_screen.dart';

import 'harness.dart';

/// Screens the other shots don't reach: the lock screen, the trust
/// prompts, and Settings in the light theme.
void main() {
  setUpAll(loadFonts);

  for (final device in Device.common) {
    testWidgets('lock ${device.name}', (tester) async {
      final scope = (await tester.runAsync(seededScope))!;
      await shot(
        tester,
        'lock',
        Builder(
          builder: (context) => LockScreen(
            lock: AppLock(
              settings: AppScope.of(context).settings,
              vault: AppScope.of(context).vault,
            ),
            onErase: () async {},
          ),
        ),
        scope: scope,
        device: device,
      );
    });
  }

  for (final device in Device.common) {
    for (final danger in <bool>[false, true]) {
      testWidgets('trust ${device.name} $danger', (tester) async {
        final scope = (await tester.runAsync(seededScope))!;
        await shot(
          tester,
          danger ? 'trust_changed' : 'trust_new',
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => showTrustDialog(
                    context,
                    title: danger
                        ? 'Host Key Changed'
                        : 'Trust This Host?',
                    body: danger
                        ? "The key for 192.0.2.4:22 isn't the one previously "
                              'accepted. Only continue if you know why it '
                              'changed.'
                        : 'First connection to 192.0.2.4:22. Check that the '
                              'fingerprint matches the server before you '
                              'trust it.',
                    details: <(String, String)>[
                      if (danger)
                        (
                          'Previously',
                          'SHA256:q3Xl0cN8QeWm1r6o9k2aZbT4yV7uJ5sHdGfPiLxEo0',
                        ),
                      (
                        danger ? 'Now' : 'Fingerprint',
                        'SHA256:Zb2fJ9wQ1pLx7mN4rT6yU8iO0aS3dF5gH7jK9lZcV1',
                      ),
                    ],
                    acceptLabel: danger ? 'Trust New Key' : 'Trust',
                    danger: danger,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
          scope: scope,
          device: device,
          then: (tester) async {
            await tester.tap(find.text('Open'));
            await tester.pumpAndSettle();
          },
        );
      });
    }
  }

  for (final device in <Device>[Device.phone, Device.desktop]) {
    testWidgets('settings light ${device.name}', (tester) async {
      final scope = (await tester.runAsync(seededScope))!;
      await shot(
        tester,
        'settings',
        const SettingsScreen(),
        scope: scope,
        device: device,
        brightness: Brightness.light,
      );
    });
  }
}
