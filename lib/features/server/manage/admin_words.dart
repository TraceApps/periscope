import '../../../core/format.dart';
import '../../../l10n/l10n.dart';

/// How the admin pages put their facts into words, the same as the web
/// console's admin-words.js (tests/admin-words.test.mjs expects the same):
/// a person's line under their name on a phone, a computer's version and
/// update state on Deploy, and the extras on an Activity row.

/// "Just now" and "Yesterday" in lower case inside a sentence.
String _midSentence(AppLocalizations l, String when) =>
    when == l.timeJustNow || when == l.timeYesterday
    ? when.toLowerCase()
    : when;

/// Under a person's name on a phone: "vic, 2 computers, Last active 5 min
/// ago".
String personLine(AppLocalizations l, Map<String, Object?> p, {DateTime? now}) {
  final last = (p['last_active'] as num?)?.toInt();
  final when = last == null || last == 0
      ? l.manageNever.toLowerCase()
      : _midSentence(
          l,
          timeAgo(DateTime.fromMillisecondsSinceEpoch(last * 1000), l, now: now),
        );
  return <String>[
    '${p['username']}',
    l.hostsCount((p['computers'] as num?)?.toInt() ?? 0),
    l.peopleLastActive(when),
  ].join(', ');
}

/// What a computer runs, on Deploy: "Linux x86_64, version 1.0.0", or only
/// the kind while its version isn't known (never "version ?").
String deployInfo(AppLocalizations l, Map<String, Object?> d) {
  final label = <Object?>[d['label'], d['arch']]
      .whereType<String>()
      .firstWhere((s) => s.isNotEmpty, orElse: () => '?');
  final version = d['version'];
  return version is String && version.isNotEmpty
      ? l.deployComputerInfo(label, version)
      : label;
}

/// Where a computer stands on Deploy, then when an update would happen:
/// "Out of Date, after the session", "Version unknown, offline".
String deployState(AppLocalizations l, Map<String, Object?> d) {
  final version = d['version'];
  final known = version is String && version.isNotEmpty;
  final state = !known && d['state'] == 'unknown'
      ? l.deployVersionUnknown
      : switch (d['state']) {
          'current' => l.agentCurrent,
          'behind' => l.agentBehind,
          'no-build' => l.agentNoBuild,
          _ => l.agentUnknown,
        };
  final note = d['online'] != true
      ? l.deployNoteOffline
      : d['state'] == 'behind' && d['in_use'] == true
      ? l.deployNoteAfterSession
      : '';
  return '$state$note';
}

/// An Activity row's extras, in one order on every side: Undone, where it
/// came from, then the time.
List<String> activityExtras(
  AppLocalizations l,
  Map<String, Object?> e,
  String when,
) {
  final ip = e['ip'];
  return <String>[
    if (e['undone'] == true) l.activityUndone,
    if (ip is String && ip.isNotEmpty) l.activityFrom(ip),
    when,
  ];
}
