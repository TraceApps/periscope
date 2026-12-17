// Recordings kept on the server, worded as the web console's
// recordings.js words them (design/recording-cases.json,
// web/tests/recordings.test.mjs, test/recordings_test.dart).

import '../../../l10n/l10n.dart';
import '../../files/downloads.dart' show formatBytes;
import 'events.dart' show eventDuration;

/// A recording as the server lists it (GET /api/recordings).
typedef Recording = Map<String, Object?>;

/// The words said under a recording, by their keys in order: nothing could
/// be kept, then why it was cut short. A reason this side doesn't know says
/// nothing.
List<String> recordingNoteKeys(Recording r) => <String>[
  if (r['state'] == 'empty') 'recordingNotKept',
  ?switch (r['cut']) {
    'restarted' => 'recordingCutRestarted',
    'disk_full' => 'recordingCutDiskFull',
    'failed' => 'recordingCutFailed',
    'dropped' => 'recordingCutDropped',
    _ => null,
  },
];

/// The same words.
List<String> recordingNotes(AppLocalizations l, Recording r) => <String>[
  for (final k in recordingNoteKeys(r))
    switch (k) {
      'recordingNotKept' => l.recordingNotKept,
      'recordingCutRestarted' => l.recordingCutRestarted,
      'recordingCutDiskFull' => l.recordingCutDiskFull,
      'recordingCutDropped' => l.recordingCutDropped,
      _ => l.recordingCutFailed,
    },
];

/// "Sam Rivera" from "Sam Rivera (Chrome on Linux)": the person, without
/// what they connected with (the server's person_of).
String personOf(String name) {
  if (!name.endsWith(')')) return name;
  final i = name.lastIndexOf(' (');
  if (i <= 0 || name.substring(0, i).trim().isEmpty) return name;
  return name.substring(0, i);
}

/// Who was in it, each person once, in the order they came, and whether
/// the server itself let them in ([vouched]: those it did, by the names
/// they connected as; null from a server before it said, all taken as
/// confirmed). The rest are only the computer's word.
List<({String name, bool confirmed})> peopleIn(List<Object?>? people, List<Object?>? vouched) {
  final out = <({String name, bool confirmed})>[];
  for (final p in people ?? const <Object?>[]) {
    if (p is! String) continue;
    final n = personOf(p);
    final confirmed = vouched == null || vouched.contains(p);
    final i = out.indexWhere((x) => x.name == n);
    if (i < 0) {
      out.add((name: n, confirmed: confirmed));
    } else if (confirmed) {
      out[i] = (name: n, confirmed: true);
    }
  }
  return out;
}

/// Who was in it, in words: "Sam Rivera, Pat (unconfirmed)". [unconfirmed]
/// words one the server didn't let in (the app's recordingPersonUnconfirmed).
String peopleLine(List<Object?>? people, [List<Object?>? vouched, String Function(String name)? unconfirmed]) => <String>[
  for (final p in peopleIn(people, vouched)) p.confirmed || unconfirmed == null ? p.name : unconfirmed(p.name),
].join(', ');

/// Whether any of them is only the computer's word.
bool anyUnconfirmed(List<Object?>? people, List<Object?>? vouched) => peopleIn(people, vouched).any((p) => !p.confirmed);

/// [r]'s people in words, as the app says them.
String recordingPeople(AppLocalizations l, Map<String, Object?> r) =>
    peopleLine(r['people'] is List ? r['people']! as List : null, r['vouched'] is List ? r['vouched']! as List : null, l.recordingPersonUnconfirmed);

/// The facts shown for a recording, by their keys in order: only those it
/// has (no "0 B", no "0 × 0", no sound said of one nothing was kept of).
List<String> factKeys(Recording r) {
  final people = r['people'] is List ? r['people']! as List : null;
  int n(Object? v) => (v as num?)?.toInt() ?? 0;
  return <String>[
    if (peopleIn(people, null).isNotEmpty) 'recordingPeople',
    'recordingStarted',
    if (n(r['seconds']) > 0) 'recordingLength',
    if (n(r['size']) > 0) 'recordingSize',
    if (n(r['width']) > 0 && n(r['height']) > 0) 'recordingPicture',
    if (r['state'] != 'empty') 'recordingSound',
  ];
}

/// "H.264" or "H.265".
String codecLabel(Object? codec) => codec == 'h265' ? 'H.265' : 'H.264';

/// Whether a player here plays it: H.265 only where [h265] says so (the
/// web's browser check; the app hands it to the device's player, which is
/// asked with true).
bool playable(Object? codec, {required bool h265}) => codec != 'h265' || h265;

/// Why a recording couldn't be kept, as Activity says it (a lowercase
/// clause), by key.
String recordingWhyKey(Object? cut) => switch (cut) {
  'restarted' => 'recordingWhyRestarted',
  'disk_full' => 'recordingWhyDiskFull',
  'dropped' => 'recordingWhyDropped',
  _ => 'recordingWhyFailed',
};

String recordingWhy(AppLocalizations l, Object? cut) => switch (recordingWhyKey(cut)) {
  'recordingWhyRestarted' => l.recordingWhyRestarted,
  'recordingWhyDiskFull' => l.recordingWhyDiskFull,
  'recordingWhyDropped' => l.recordingWhyDropped,
  _ => l.recordingWhyFailed,
};

/// What a recording_saved entry says: its key and its words' parts. A
/// reason this side doesn't know isn't said to be cut short (as the notes
/// say nothing of it); with nobody named, nobody is said.
({String key, String length, String size, String people, String why}) savedArgs(
  AppLocalizations l,
  Map<String, Object?> d,
) {
  final size = (d['size'] as num?)?.toInt() ?? 0;
  final people = recordingPeople(l, d);
  if (size == 0) {
    return (key: 'evRecordingNotKept', length: '', size: '', people: people, why: recordingWhyKey(d['cut']));
  }
  final cut = const <String>{'restarted', 'disk_full', 'failed', 'dropped'}.contains(d['cut']);
  return (
    key: switch ((cut, people.isEmpty)) {
      (false, false) => 'evRecordingSaved',
      (false, true) => 'evRecordingSavedNoPeople',
      (true, false) => 'evRecordingSavedCut',
      (true, true) => 'evRecordingSavedCutNoPeople',
    },
    length: eventDuration(l, (d['seconds'] as num?)?.toInt() ?? 0),
    size: formatBytes(size),
    people: people,
    why: '',
  );
}

/// What a recordings_pruned entry says: its key (why they went), how many,
/// and from which computers.
({String key, int count, String computers, int days, String gb}) prunedArgs(Map<String, Object?> d) => (
  key: switch (d['why']) {
    'age' => 'evRecordingsPrunedAge',
    'unfinished' => 'evRecordingsPrunedUnfinished',
    _ => 'evRecordingsPrunedSpace',
  },
  count: (d['count'] as num?)?.toInt() ?? 0,
  computers: andList(<String>[
    for (final c in d['computers'] is List ? d['computers']! as List : const <Object?>[])
      if (c is String) c,
  ]),
  days: (d['days'] as num?)?.toInt() ?? 0,
  gb: '${d['gb'] ?? ''}',
);

/// The picture: "H.264 at 1920 × 1080".
String pictureLine(AppLocalizations l, Recording r) =>
    l.recordingPictureValue(codecLabel(r['codec']), '${r['width'] ?? 0}', '${r['height'] ?? 0}');

/// Whether an Activity entry is a recording kept that this reader may play
/// (the server says so): Play Recording.
bool hasRecording(Map<String, Object?> e) =>
    e['kind'] == 'recording_saved' && e['recording'] == true && e['detail'] is Map && (e['detail']! as Map)['recording'] is num;
