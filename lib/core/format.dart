/// "just now", "5m ago", "yesterday": how long ago [when] was, in the few
/// words a list row has room for.
String timeAgo(DateTime when, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final d = at.difference(when);
  if (d.isNegative || d.inSeconds < 45) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  final days = DateTime(
    at.year,
    at.month,
    at.day,
  ).difference(DateTime(when.year, when.month, when.day)).inDays;
  if (days == 1) return 'yesterday';
  if (days < 7) return '${days}d ago';
  const months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final label = '${months[when.month - 1]} ${when.day}';
  return when.year == at.year ? label : '$label, ${when.year}';
}
