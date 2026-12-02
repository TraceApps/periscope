// The same cases as web/tests/signed-in.test.mjs: one sign-in reads the same
// in the app and the web console.
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/features/server/manage/signed_in.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';

void main() {
  final l = AppLocalizationsEn();
  final now = DateTime.utc(2026, 12, 2, 12);
  int at(int secondsAgo) => now.millisecondsSinceEpoch ~/ 1000 - secondsAgo;

  test('a sign-in is named by its browser or app and its system', () {
    expect(
      signedInName(l, {'client': 'Firefox', 'system': 'Linux'}),
      'Firefox on Linux',
    );
    expect(
      signedInName(l, {'client': 'Periscope', 'system': 'Android', 'app': true}),
      'Periscope on Android',
    );
    expect(signedInName(l, {'client': 'Periscope', 'system': null}), 'Periscope');
    expect(signedInName(l, {'client': null, 'system': 'Windows'}), 'Windows');
    // From before these were kept.
    expect(signedInName(l, {'client': null, 'system': null}), 'Unknown device');
    expect(signedInName(l, {}), 'Unknown device');
  });

  test('its lines say when it was used and made, and leave out what is not known', () {
    expect(
      signedInLines(l, {
        'used': at(300),
        'address': '203.0.113.7',
        'created': at(7200),
      }, now: now),
      <String>['Last used: 5 min ago, from 203.0.113.7', 'Signed in: 2 h ago'],
    );
    expect(
      signedInLines(l, {'used': at(10), 'address': null, 'created': null}, now: now),
      <String>['Last used: Just now'],
    );
    expect(
      signedInLines(l, {'used': null, 'address': null, 'created': null}, now: now),
      isEmpty,
    );
  });

  test('a browser, a phone and a computer each have their picture', () {
    expect(signedInIcon({'app': false, 'system': 'Android'}), PsIcons.browser);
    expect(signedInIcon({'app': true, 'system': 'Android'}), PsIcons.deviceMobile);
    expect(signedInIcon({'app': true, 'system': 'iOS'}), PsIcons.deviceMobile);
    expect(signedInIcon({'app': true, 'system': 'Linux'}), PsIcons.laptop);
  });
}
