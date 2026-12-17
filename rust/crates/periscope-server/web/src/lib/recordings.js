// Recordings kept on the server (the server's recordings.rs): a recording
// in words, for the Recordings pages and Activity. The server decides what
// there is and who sees it; this only words it, the same as the app's
// recordings.dart (design/recording-cases.json, test/recordings_test.dart).
import { t, andList } from './i18n.js';

/** Opens Recordings ([id]: one recording) from [from] ('/activity' or
 *  '/server'), as the sidebar's links do (Shell.svelte takes it). */
export function openRecordings(id = null, from = '/activity') {
  history.pushState({ from }, '', id == null ? '/recordings' : `/recordings/${id}`);
  dispatchEvent(new PopStateEvent('popstate'));
}

/** The list's filters as its address says them ("?device=3"), for a
 *  recording's Back to come back to the same list. */
export const listFilters = { query: '' };

/** Activity entries with a recording to play: one kept, still there, that
 *  this reader may see (the server says). */
export const hasRecording = (e) => e.kind === 'recording_saved' && e.recording === true && typeof e.detail?.recording === 'number';

const CUT = { restarted: 'Restarted', disk_full: 'DiskFull', failed: 'Failed', dropped: 'Dropped' };

/** What's said under a recording, as string keys, in order: nothing kept,
 *  and why it ended before its session did. */
export function noteKeys(r) {
  const keys = [];
  if (r.state === 'empty') keys.push('recordingNotKept');
  if (CUT[r.cut]) keys.push(`recordingCut${CUT[r.cut]}`);
  return keys;
}

/** The same in words. */
export const notes = (r) => noteKeys(r).map(word);

/** A key from here in words (each said once, literally, for the shared
 *  table's check). */
function word(key) {
  switch (key) {
    case 'recordingNotKept': return t('recordingNotKept');
    case 'recordingCutRestarted': return t('recordingCutRestarted');
    case 'recordingCutDiskFull': return t('recordingCutDiskFull');
    case 'recordingCutFailed': return t('recordingCutFailed');
    case 'recordingCutDropped': return t('recordingCutDropped');
    case 'recordingWhyRestarted': return t('recordingWhyRestarted');
    case 'recordingWhyDiskFull': return t('recordingWhyDiskFull');
    case 'recordingWhyDropped': return t('recordingWhyDropped');
    default: return t('recordingWhyFailed');
  }
}

/** Activity's line for a recording kept (recording_saved), in words:
 *  [args] are its length and size, worded by the caller. */
export function savedLine(d, pc, args) {
  const k = savedKey(d);
  if (k.why) return t('evRecordingNotKept', { pc, why: word(k.why) });
  const a = { pc, ...args, people: recordingPeople(d) };
  switch (k.key) {
    case 'evRecordingSavedCut': return t('evRecordingSavedCut', a);
    case 'evRecordingSavedCutNoPeople': return t('evRecordingSavedCutNoPeople', a);
    case 'evRecordingSavedNoPeople': return t('evRecordingSavedNoPeople', a);
    default: return t('evRecordingSaved', a);
  }
}

/** Activity's line for recordings that went (recordings_pruned): its key
 *  (why they went) and its parts. */
export function prunedArgs(d) {
  const key = { age: 'evRecordingsPrunedAge', unfinished: 'evRecordingsPrunedUnfinished' }[d?.why] ?? 'evRecordingsPrunedSpace';
  return { key, count: d?.count ?? 0, computers: andList((d?.computers ?? []).filter((c) => typeof c === 'string')), days: d?.days ?? 0, gb: String(d?.gb ?? '') };
}

/** The same in words. */
export function prunedLine(d) {
  const a = prunedArgs(d);
  switch (a.key) {
    case 'evRecordingsPrunedAge': return t('evRecordingsPrunedAge', a);
    case 'evRecordingsPrunedUnfinished': return t('evRecordingsPrunedUnfinished', a);
    default: return t('evRecordingsPrunedSpace', a);
  }
}

/** Why a recording couldn't be kept, for Activity's line: its key. */
export const whyKey = (cut) => `recordingWhy${CUT[cut] ?? 'Failed'}`;

/** "Sam Rivera (Chrome on Linux)" is "Sam Rivera": who connected, without
 *  what with (the server's person_of). */
export function personOf(name) {
  const m = /^(.*\S) \([^()]*\)$/.exec(name);
  return m ? m[1] : name;
}

/** Who was in it, each person once, in the order they came, and whether
 *  the server itself let them in ([vouched]: those it did, by the names
 *  they connected as; null from a server before it said, all taken as
 *  confirmed). The rest are only the computer's word. */
export function peopleIn(people, vouched = null) {
  const out = [];
  for (const p of people ?? []) {
    if (typeof p !== 'string') continue;
    const name = personOf(p);
    const confirmed = vouched == null || vouched.includes(p);
    const had = out.find((x) => x.name === name);
    if (!had) out.push({ name, confirmed });
    else if (confirmed) had.confirmed = true;
  }
  return out;
}

/** Who was in it, in words: "Sam Rivera, Kim Lee"; with [unconfirmed],
 *  one the server didn't let in worded by it. */
export function peopleLine(people, vouched = null, unconfirmed = null) {
  return peopleIn(people, vouched).map((p) => (p.confirmed || !unconfirmed ? p.name : unconfirmed(p.name))).join(', ');
}

/** Whether any of them is only the computer's word. */
export const anyUnconfirmed = (people, vouched) => peopleIn(people, vouched).some((p) => !p.confirmed);

/** [r]'s people in words: "Sam Rivera, Pat (unconfirmed)". */
export const recordingPeople = (r) => peopleLine(r?.people, Array.isArray(r?.vouched) ? r.vouched : null, (name) => t('recordingPersonUnconfirmed', { name }));

/** The facts shown for a recording, by their keys in order: only those it
 *  has (no "0 B", no "0 × 0", no sound said of one nothing was kept of). */
export function factKeys(r) {
  const n = (v) => Number(v) || 0;
  return [
    peopleIn(r.people).length ? 'recordingPeople' : null,
    'recordingStarted',
    n(r.seconds) > 0 ? 'recordingLength' : null,
    n(r.size) > 0 ? 'recordingSize' : null,
    n(r.width) > 0 && n(r.height) > 0 ? 'recordingPicture' : null,
    r.state !== 'empty' ? 'recordingSound' : null,
  ].filter(Boolean);
}

/** "H.264" or "H.265". */
export const codecLabel = (codec) => (codec === 'h265' ? 'H.265' : 'H.264');

/** Whether this browser's player is offered: H.265 only where the browser
 *  says it plays it ([h265]). */
export const playable = (codec, h265) => codec !== 'h265' || h265;

/** Whether this browser plays H.265 in an MP4. */
export function playsH265() {
  try {
    return document.createElement('video').canPlayType('video/mp4; codecs="hvc1.1.6.L93.B0"') !== '';
  } catch {
    return false;
  }
}

/** Activity's line for a recording kept (recording_saved): its key, and
 *  for one that couldn't be kept, why (a key). A reason this side doesn't
 *  know isn't said to be cut short (as the notes say nothing of it); with
 *  nobody named, nobody is said. */
export function savedKey(d) {
  if (!d?.size) return { key: 'evRecordingNotKept', why: whyKey(d?.cut) };
  const nobody = peopleIn(d.people).length === 0;
  return { key: `${CUT[d.cut] ? 'evRecordingSavedCut' : 'evRecordingSaved'}${nobody ? 'NoPeople' : ''}` };
}

const two = (n) => String(n).padStart(2, '0');

/** A recording's file name: the computer and when it started, in this
 *  browser's time, as the app and the browser viewer name a recording
 *  ("Desk 2026-12-17-14-05-09.mp4"). */
export function recordingFileName(computer, started) {
  const d = new Date(started * 1000);
  const name = String(computer ?? '').replace(/[/\\:*?"<>|]/g, '-').trim() || 'Recording';
  return `${name} ${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}-${two(d.getHours())}-${two(d.getMinutes())}-${two(d.getSeconds())}.mp4`;
}
