import 'package:intl/intl.dart';

import '../l10n/l10n.dart';

/// "Just now", "5 min ago", "Yesterday": how long ago [when] was, in the few
/// words a list row has room for, in [l]'s language.
String timeAgo(DateTime when, AppLocalizations l, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final d = at.difference(when);
  if (d.isNegative || d.inSeconds < 45) return l.timeJustNow;
  if (d.inMinutes < 60) return l.timeMinutesAgo(d.inMinutes);
  if (d.inHours < 24) return l.timeHoursAgo(d.inHours);
  final days = DateTime(
    at.year,
    at.month,
    at.day,
  ).difference(DateTime(when.year, when.month, when.day)).inDays;
  if (days == 1) return l.timeYesterday;
  if (days < 7) return l.timeDaysAgo(days);
  final format = when.year == at.year
      ? DateFormat.MMMd(l.localeName)
      : DateFormat.yMMMd(l.localeName);
  return format.format(when);
}
