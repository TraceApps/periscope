// Settings search finds only what the page it opens shows.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/settings/settings_screen.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  List<String> titles(LockShown lock) =>
      settingsSearchTitles(l, TargetPlatform.linux, lock);

  test('no App Lock rows where the device has no App Lock', () {
    final t = titles((can: false, on: false, biometrics: false));
    expect(t, isNot(contains(l.settingsAppLock)));
    expect(t, isNot(contains(l.settingsLockBiometric)));
    expect(t, isNot(contains(l.settingsLockAfter)));
    expect(t, isNot(contains(l.settingsChangePin)));
  });

  test('App Lock off: only the switch to turn it on', () {
    final t = titles((can: true, on: false, biometrics: true));
    expect(t, contains(l.settingsAppLock));
    expect(t, isNot(contains(l.settingsLockAfter)));
    expect(t, isNot(contains(l.settingsLockBiometric)));
  });

  test('App Lock on: its rows, and fingerprint or face only where there is one', () {
    expect(
      titles((can: true, on: true, biometrics: false)),
      allOf(contains(l.settingsLockAfter), contains(l.settingsChangePin), isNot(contains(l.settingsLockBiometric))),
    );
    expect(titles((can: true, on: true, biometrics: true)), contains(l.settingsLockBiometric));
  });
}
