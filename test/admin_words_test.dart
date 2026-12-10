// The admin pages' words, as the web console's admin-words.js puts them
// (web/tests/admin-words.test.mjs expects the same).
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/admin_words.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';

void main() {
  final l = AppLocalizationsEn();
  final now = DateTime.utc(2026, 12, 10, 12);
  final sec = now.millisecondsSinceEpoch ~/ 1000;

  test('a person on a phone: username, computers, when they were last about', () {
    expect(
      personLine(l, {'username': 'vic', 'computers': 0, 'last_active': null}, now: now),
      'vic, 0 computers, Last active never',
    );
    expect(
      personLine(l, {'username': 'rig', 'computers': 1, 'last_active': sec - 300}, now: now),
      'rig, 1 computer, Last active 5 min ago',
    );
    expect(
      personLine(l, {'username': 'jo', 'computers': 3, 'last_active': sec - 10}, now: now),
      'jo, 3 computers, Last active just now',
    );
  });

  test('a computer whose version is not known says so, never "version ?"', () {
    final d = <String, Object?>{'label': 'Linux x86_64', 'version': null, 'state': 'unknown', 'online': false};
    expect(deployInfo(l, d), 'Linux x86_64');
    expect(deployState(l, d), 'Version unknown, offline');
    expect('${deployInfo(l, d)} · ${deployState(l, d)}', 'Linux x86_64 · Version unknown, offline');
  });

  test('a known version reads with its state and when an update happens', () {
    expect(deployInfo(l, {'label': 'Linux x86_64', 'version': '1.0.0'}), 'Linux x86_64, version 1.0.0');
    expect(deployState(l, {'version': '1.0.0', 'state': 'behind', 'online': true, 'in_use': true}), 'Out of Date, after the session');
    expect(deployState(l, {'version': '1.0.0', 'state': 'current', 'online': true}), 'Up to Date');
    expect(deployState(l, {'version': '1.0.0', 'state': 'no-build', 'online': false}), 'No Build on This Server, offline');
    expect(deployState(l, {'version': '1.0.0', 'state': 'unknown', 'online': true}), 'Not Known Yet');
  });

  test("an Activity row's extras: Undone, From, then the time", () {
    expect(activityExtras(l, {'undone': true, 'ip': '192.0.2.4'}, '1:32 AM'), ['Undone', 'from 192.0.2.4', '1:32 AM']);
    expect(activityExtras(l, {}, '1:32 AM'), ['1:32 AM']);
  });
}
