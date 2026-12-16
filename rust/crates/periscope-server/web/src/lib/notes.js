// Leave a Note: whether a note may be left as typed, how each note left is
// doing, and what the computer's page says of its agent. The app's
// note_logic.dart, case for case (design/note-cases.json,
// web/tests/notes.test.mjs); the browser viewer's More row is its own
// <note-logic> block, tested against the same cases.
import { t } from './i18n.js';

/** The longest a note may be, in characters (the server's cap too). */
export const NOTE_MOST = 2000;

/** How many characters [text] counts as, as the server counts them. */
export const noteLength = (text) => [...(text ?? '').trim()].length;

/** 'ok', 'empty' or 'long' (over NOTE_MOST once trimmed). */
export function noteCheck(text) {
  const n = noteLength(text);
  if (n === 0) return 'empty';
  return n > NOTE_MOST ? 'long' : 'ok';
}

/** A note from the server's list: 'waiting', 'delivered' or 'read'. */
export function noteState(note) {
  if (note.read_at != null) return 'read';
  if (note.delivered_at != null) return 'delivered';
  return 'waiting';
}

/** The ARB key for the agent's word on notes ('ok', 'update', 'cant'), or null. */
export function noteGapKey(agent) {
  return agent === 'update' ? 'noteUpdateAgent' : agent === 'cant' ? 'noteCantShow' : null;
}

/** That in words, for [host]. */
export function noteGapText(key, host) {
  if (key === 'noteUpdateAgent') return t('noteUpdateAgent', { host });
  if (key === 'noteCantShow') return t('noteCantShow', { host });
  return '';
}
