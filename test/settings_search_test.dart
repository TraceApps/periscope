// Settings search finds only what the page it opens shows.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/settings/settings_screen.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  List<String> titles(LockShown lock) =>
      settingsSearchTitles(l, TargetPlatform.linux, lock);

  // Every row a Settings page shows (a switch, a link or a slider) is in the
  // search index, or named here with why it isn't: the index is kept by hand,
  // and rows went missing from it (Delete from the Server, Import from
  // Remmina, Allow Remote Access).
  test('search finds every row the Settings pages show', () {
    const pages = <String>[
      'lib/features/settings/settings_screen.dart',
      'lib/features/backup/backup_settings.dart',
      'lib/features/lock/app_lock_settings.dart',
      'lib/features/settings/remote_access_settings.dart',
      'lib/features/server/server_settings.dart',
    ];
    const notSearched = <String, String>{
      'settingsTileAdd': 'only once a tile host is chosen, beside it',
      'settingsPipelineTest': 'on the Diagnostics page, which search finds',
      'syncConflicts': 'a notice, there only while changes wait',
      'syncHeld': 'a notice, there only after hosts were kept',
      'serverSignIn': 'the same as Sign In (navSignIn)',
      'serverSignOut': 'on the account card, beside who is signed in',
    };
    final screen = File(pages.first).readAsStringSync();
    final start = screen.indexOf('List<_Entry> _searchIndex(');
    final end = screen.indexOf('\n}\n', start);
    final indexed = <String>{
      for (final m in RegExp(r'l\.(\w+)').allMatches(screen.substring(start, end))) m.group(1)!,
    };
    final missing = <String>[];
    for (final page in pages) {
      var src = File(page).readAsStringSync();
      if (page == pages.first) src = src.substring(0, start) + src.substring(end);
      for (final row in RegExp(r'Settings(?:Switch|Link|Slider)\(').allMatches(src)) {
        final title = RegExp(r'title:\s*(?:l|context\.l10n|ctx\.l10n)\.(\w+)')
            .firstMatch(src.substring(row.end, (row.end + 400).clamp(0, src.length)));
        final key = title?.group(1);
        if (key != null && !indexed.contains(key) && !notSearched.containsKey(key)) {
          missing.add('$page: $key');
        }
      }
    }
    expect(missing, isEmpty, reason: 'add these to _searchIndex in settings_screen.dart');
  });

  test('the video decoding rows are found wherever they show', () {
    const lock = (can: false, on: false, biometrics: false);
    for (final p in <TargetPlatform>[TargetPlatform.android, TargetPlatform.linux, TargetPlatform.windows]) {
      final t = settingsSearchTitles(l, p, lock);
      expect(t, contains(l.settingsHardwareDecode), reason: '$p');
      expect(t, contains(l.settingsVideoCodec), reason: '$p');
    }
    final mac = settingsSearchTitles(l, TargetPlatform.macOS, lock);
    expect(mac, isNot(contains(l.settingsHardwareDecode)));
  });

  test('rows are found only where they show', () {
    const lock = (can: false, on: false, biometrics: false);
    // Full Screen on Phones shows on every platform.
    expect(titles(lock), contains(l.settingsImmersive));
    // The magnifier's row is there only while Touch Mode is Direct.
    List<String> touch(bool direct) =>
        settingsSearchTitles(l, TargetPlatform.android, lock, directTouch: direct);
    expect(touch(true), contains(l.settingsMagnifier));
    expect(touch(false), isNot(contains(l.settingsMagnifier)));
  });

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
