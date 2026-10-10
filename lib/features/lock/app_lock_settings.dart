import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/settings/settings_store.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import 'app_lock.dart';
import 'lock_screen.dart';

/// Settings, Security: turning the app lock on and off, and how it behaves.
class AppLockSettings extends StatelessWidget {
  const AppLockSettings({super.key});

  Future<String?> _choosePin(BuildContext context) => Navigator.of(context)
      .push<String>(
        MaterialPageRoute<String>(builder: (_) => const ChoosePinScreen()),
      );

  Future<bool> _confirm(BuildContext context, AppLock lock) async =>
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(builder: (_) => ConfirmPinScreen(lock: lock)),
      ) ==
      true;

  Future<void> _toggle(BuildContext context, AppLock lock, bool on) async {
    if (on) {
      final pin = await _choosePin(context);
      if (pin != null) await lock.setPin(pin);
    } else if (await _confirm(context, lock)) {
      await lock.turnOff();
    }
  }

  Future<void> _changePin(BuildContext context, AppLock lock) async {
    if (!await _confirm(context, lock) || !context.mounted) return;
    final pin = await _choosePin(context);
    if (pin != null) await lock.setPin(pin);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final lock = scope.lock;
    if (lock == null) return const SizedBox.shrink();
    final l = context.l10n;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[lock, scope.settings]),
      builder: (context, _) {
        final s = scope.settings;
        final on = s.appLock;
        final android = Theme.of(context).platform == TargetPlatform.android;
        return SettingsGroup(
          title: l.settingsAppLockTitle,
          footer: on && android ? l.settingsAppLockFooter : null,
          children: <Widget>[
            SettingsSwitch(
              icon: PsIcons.lock,
              title: l.settingsAppLock,
              subtitle: l.settingsAppLockBody,
              value: on,
              onChanged: (v) => _toggle(context, lock, v),
            ),
            if (on) ...<Widget>[
              if (lock.biometricsAvailable)
                SettingsSwitch(
                  icon: PsIcons.fingerprint,
                  title: l.settingsLockBiometric,
                  subtitle: l.settingsLockBiometricBody,
                  value: s.lockBiometric,
                  onChanged: s.setLockBiometric,
                ),
              SettingsChoice<LockAfter>(
                icon: PsIcons.timer,
                title: l.settingsLockAfter,
                subtitle: l.settingsLockAfterBody,
                value: s.lockAfter,
                options: <LockAfter, String>{
                  LockAfter.immediately: l.lockAfterImmediately,
                  LockAfter.oneMinute: l.lockAfterOneMinute,
                  LockAfter.fiveMinutes: l.lockAfterFiveMinutes,
                  LockAfter.fifteenMinutes: l.lockAfterFifteenMinutes,
                },
                onChanged: s.setLockAfter,
              ),
              SettingsLink(
                icon: PsIcons.numpad,
                title: l.settingsChangePin,
                onTap: () => _changePin(context, lock),
              ),
              SettingsLink(
                icon: PsIcons.clockCountdown,
                title: l.settingsLockNow,
                onTap: lock.lock,
              ),
            ],
          ],
        );
      },
    );
  }
}
