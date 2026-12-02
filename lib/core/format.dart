import 'package:intl/intl.dart';

import '../l10n/l10n.dart';

/// How many calendar days from [from] to [to], in local time: counted on
/// dates, so a day of 23 or 25 hours (daylight saving) is still one day.
int calendarDays(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// "Just now", "5 min ago", "Yesterday": how long ago [when] was, in the few
/// words a list row has room for, in [l]'s language.
String timeAgo(DateTime when, AppLocalizations l, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final d = at.difference(when);
  if (d.isNegative || d.inSeconds < 45) return l.timeJustNow;
  // 45 to 59 seconds is a minute, never "0 min ago".
  if (d.inMinutes < 60) return l.timeMinutesAgo(d.inMinutes < 1 ? 1 : d.inMinutes);
  if (d.inHours < 24) return l.timeHoursAgo(d.inHours);
  final days = calendarDays(when, at);
  if (days == 1) return l.timeYesterday;
  if (days < 7) return l.timeDaysAgo(days);
  final format = when.year == at.year
      ? DateFormat.MMMd(l.localeName)
      : DateFormat.yMMMd(l.localeName);
  return format.format(when);
}

/// A count with its thousands apart, "2,000", as the transfers' "214 of
/// 2,000" says it.
String formatCount(int n) {
  final digits = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}
