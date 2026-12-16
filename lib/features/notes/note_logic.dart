// Leave a Note: whether a session's More offers it and why not, whether a
// note may be left as typed, and how each note left is doing. The same
// cases as the web console's notes.js and the browser viewer's
// <note-logic> block (design/note-cases.json, test/note_logic_test.dart,
// web/tests/notes.test.mjs). The agent says what it can (About.notes) and
// the server how each note is doing; this only words it.

import '../../l10n/l10n.dart';

/// The longest a note may be, in characters (the server's and the agent's
/// cap too).
const int noteMost = 2000;

/// More's Leave a Note row: shown, can be picked, and why not ('update':
/// the agent's from before notes).
typedef NoteMenu = ({bool show, bool enabled, String? why});

const NoteMenu noteMenuHidden = (show: false, enabled: false, why: null);

/// The row for a session: a Periscope [agent]'s, not a [phone] being
/// helped or a share link's [guest], with the agent's About [notes]
/// (null from an agent from before notes). False is a computer that can't
/// show one (no desktop for the card, a browser being helped): not
/// offered, since it would never arrive.
NoteMenu noteMenu({
  required bool agent,
  required bool phone,
  required bool guest,
  required bool? notes,
}) {
  if (!agent || phone || guest) return noteMenuHidden;
  return switch (notes) {
    true => (show: true, enabled: true, why: null),
    null => (show: true, enabled: false, why: 'update'),
    false => noteMenuHidden,
  };
}

/// Whether [text] may be left: 'ok', 'empty' or 'long' (over [noteMost]
/// characters once trimmed, counted as the server counts them).
String noteCheck(String text) {
  final t = text.trim();
  if (t.isEmpty) return 'empty';
  return t.runes.length > noteMost ? 'long' : 'ok';
}

/// How many characters [text] counts as.
int noteLength(String text) => text.trim().runes.length;

/// A note from the server's list: 'waiting' (not at the computer yet),
/// 'delivered' or 'read'.
String noteState(Map<String, Object?> note) {
  if (note['read_at'] != null) return 'read';
  if (note['delivered_at'] != null) return 'delivered';
  return 'waiting';
}

/// The ARB key the computer's page says for its agent's word on notes
/// ('ok', 'update', 'cant'), or null when there's nothing to say.
String? noteGapKey(String? agent) => switch (agent) {
  'update' => 'noteUpdateAgent',
  'cant' => 'noteCantShow',
  _ => null,
};

/// [key] (from [noteGapKey]) in words, for [host].
String noteGapText(AppLocalizations l, String key, String host) =>
    switch (key) {
      'noteCantShow' => l.noteCantShow(host),
      _ => l.noteUpdateAgent(host),
    };
