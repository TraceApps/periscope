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

/// Who was in it, each person once, in the order they came.
String peopleLine(List<Object?>? people) {
  final out = <String>[];
  for (final p in people ?? const <Object?>[]) {
    if (p is! String) continue;
    final n = personOf(p);
    if (!out.contains(n)) out.add(n);
  }
  return out.join(', ');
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
  _ => 'recordingWhyFailed',
};

String recordingWhy(AppLocalizations l, Object? cut) => switch (recordingWhyKey(cut)) {
  'recordingWhyRestarted' => l.recordingWhyRestarted,
  'recordingWhyDiskFull' => l.recordingWhyDiskFull,
  _ => l.recordingWhyFailed,
};

/// What a recording_saved entry says: its key and its words' parts.
({String key, String length, String size, String people, String why}) savedArgs(
  AppLocalizations l,
  Map<String, Object?> d,
) {
  final size = (d['size'] as num?)?.toInt() ?? 0;
  final people = peopleLine(d['people'] is List ? d['people']! as List : null);
  if (size == 0) {
    return (key: 'evRecordingNotKept', length: '', size: '', people: people, why: recordingWhyKey(d['cut']));
  }
  return (
    key: d['cut'] == null ? 'evRecordingSaved' : 'evRecordingSavedCut',
    length: eventDuration(l, (d['seconds'] as num?)?.toInt() ?? 0),
    size: formatBytes(size),
    people: people,
    why: '',
  );
}

/// The picture: "H.264 at 1920 × 1080".
String pictureLine(AppLocalizations l, Recording r) =>
    l.recordingPictureValue(codecLabel(r['codec']), '${r['width'] ?? 0}', '${r['height'] ?? 0}');

/// Whether an Activity entry is a recording kept that this reader may play
/// (the server says so): Play Recording.
bool hasRecording(Map<String, Object?> e) =>
    e['kind'] == 'recording_saved' && e['recording'] == true && e['detail'] is Map && (e['detail']! as Map)['recording'] is num;
