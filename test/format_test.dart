import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:periscope/core/format.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';

void main() {
  final now = DateTime(2026, 9, 24, 15, 0);
  final l = lookupAppLocalizations(const Locale('en'));

  // The app's localization delegates load this; a bare unit test must.
  setUpAll(() => initializeDateFormatting('en'));

  test('timeAgo', () {
    String ago(DateTime d) => timeAgo(d, l, now: now);
    expect(ago(now.subtract(const Duration(seconds: 10))), 'Just now');
    // 45 to 59 seconds is a minute (the web's ago() says the same).
    expect(ago(now.subtract(const Duration(seconds: 50))), '1 min ago');
    expect(ago(now.subtract(const Duration(minutes: 5))), '5 min ago');
    expect(ago(now.subtract(const Duration(hours: 3))), '3 h ago');
    expect(ago(DateTime(2026, 9, 23, 9)), 'Yesterday');
    expect(ago(DateTime(2026, 9, 20)), '4 days ago');
    expect(ago(DateTime(2026, 3, 2)), 'Mar 2');
    expect(ago(DateTime(2025, 12, 31)), 'Dec 31, 2025');
  });

  test('formatCount groups thousands as the language writes them', () {
    expect(formatCount(7, l), '7');
    expect(formatCount(2000, l), '2,000');
    expect(formatCount(1234567, l), '1,234,567');
    // A language that writes them otherwise (the words English, the
    // grouping German), as a translation will.
    expect(formatCount(2000, AppLocalizationsEn('de')), '2.000');
  });
}
