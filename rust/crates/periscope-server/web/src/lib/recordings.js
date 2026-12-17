// Recordings kept on the server (the server's recordings.rs): a recording
// in words, for the Recordings pages and Activity. The server decides what
// there is and who sees it; this only words it, the same as the app's
// recordings.dart (design/recording-cases.json, test/recordings_test.dart).
import { t } from './i18n.js';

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

const CUT = { restarted: 'Restarted', disk_full: 'DiskFull', failed: 'Failed' };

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
    case 'recordingWhyRestarted': return t('recordingWhyRestarted');
    case 'recordingWhyDiskFull': return t('recordingWhyDiskFull');
    default: return t('recordingWhyFailed');
  }
}

/** Activity's line for a recording kept (recording_saved), in words:
 *  [args] are its length, size and people, worded by the caller. */
export function savedLine(d, pc, args) {
  const k = savedKey(d);
  if (k.why) return t('evRecordingNotKept', { pc, why: word(k.why) });
  return k.key === 'evRecordingSavedCut' ? t('evRecordingSavedCut', { pc, ...args }) : t('evRecordingSaved', { pc, ...args });
}

/** Why a recording couldn't be kept, for Activity's line: its key. */
export const whyKey = (cut) => `recordingWhy${CUT[cut] ?? 'Failed'}`;

/** "Sam Rivera (Chrome on Linux)" is "Sam Rivera": who connected, without
 *  what with (the server's person_of). */
export function personOf(name) {
  const m = /^(.*\S) \([^()]*\)$/.exec(name);
  return m ? m[1] : name;
}

/** Who was in it, each person once: "Sam Rivera, Kim Lee". */
export function peopleLine(people) {
  const out = [];
  for (const p of people ?? []) {
    const who = personOf(p);
    if (!out.includes(who)) out.push(who);
  }
  return out.join(', ');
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
 *  for one that couldn't be kept, why (a key). */
export function savedKey(d) {
  if (!d?.size) return { key: 'evRecordingNotKept', why: whyKey(d?.cut) };
  return { key: CUT[d.cut] ? 'evRecordingSavedCut' : 'evRecordingSaved' };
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
