// Recordings worded as the app's recordings.dart words them
// (design/recording-cases.json, test/recordings_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { noteKeys, peopleLine, codecLabel, playable, savedKey, hasRecording, recordingFileName, personOf } from '../src/lib/recordings.js';
import { describe } from '../src/lib/events.js';
import { t } from '../src/lib/i18n.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/recording-cases.json', import.meta.url), 'utf8'));

test('what is said under a recording', () => {
  for (const c of cases.notes) assert.deepEqual(noteKeys(c.recording), c.keys, JSON.stringify(c.recording));
});

test('who was in it, each person once', () => {
  for (const c of cases.people) assert.equal(peopleLine(c.in), c.out, JSON.stringify(c.in));
  assert.equal(personOf('Sam Rivera (Chrome on Linux)'), 'Sam Rivera');
});

test('the codec, and whether this browser plays it', () => {
  for (const c of cases.codec) assert.equal(codecLabel(c.in), c.out);
  for (const c of cases.playable) assert.equal(playable(c.codec, c.h265), c.out, JSON.stringify(c));
});

test('Activity says what was kept, how long, how big and with whom', () => {
  for (const c of cases.activity) {
    const k = savedKey(c.detail);
    assert.equal(k.key, c.key);
    const line = describe({ kind: 'recording_saved', device: 'Desk', detail: c.detail, recording: true }).text;
    if (c.why) {
      assert.equal(k.why, c.why);
      assert.equal(line, t(c.key, { pc: 'Desk', why: t(c.why) }));
    } else {
      assert.equal(line, t(c.key, { pc: 'Desk', length: c.length, size: c.size, people: c.people }));
    }
  }
});

test('the other recording entries read as the app\'s', () => {
  const line = (kind, detail = {}) => describe({ kind, actor: 'Ada', device: 'Desk', detail }).text;
  assert.equal(line('recording_on'), 'Ada turned on Record Sessions');
  assert.equal(line('recording_off'), 'Ada turned off Record Sessions');
  assert.equal(line('recordings_kept', { days: 14, gb: 50 }), 'Ada set recordings to be kept 14 days, within 50 GB');
  assert.equal(line('recording_viewed', { recording: 3 }), 'Ada played a recording of Desk');
  assert.equal(line('recording_downloaded', { recording: 3 }), 'Ada downloaded a recording of Desk');
  assert.equal(line('recording_deleted', { recording: 3, seconds: 600 }), 'Ada deleted a recording of Desk (10 min)');
  assert.equal(line('recording_missed', { from: 'Sam' }), "A session on Desk wasn't recorded: its agent is older. Update the agent on Desk to record its sessions.");
  assert.equal(describe({ kind: 'recording_missed', device: 'Desk', detail: {} }).warn, true);
});

test('Play Recording only where the server says there is one to play', () => {
  assert.equal(hasRecording({ kind: 'recording_saved', recording: true, detail: { recording: 3 } }), true);
  assert.equal(hasRecording({ kind: 'recording_saved', recording: false, detail: { recording: 3 } }), false);
  assert.equal(hasRecording({ kind: 'recording_viewed', recording: true, detail: { recording: 3 } }), false);
});

test('a recording is named by its computer and when it started, here', () => {
  const at = new Date(2026, 11, 17, 14, 5, 9).getTime() / 1000;
  assert.equal(recordingFileName('Desk', at), 'Desk 2026-12-17-14-05-09.mp4');
  assert.equal(recordingFileName('a/b:c', at), 'a-b-c 2026-12-17-14-05-09.mp4');
});

test('the browser viewer says Recorded in the app\'s words', () => {
  const viewer = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
  const arb = JSON.parse(readFileSync(new URL('../../../../../lib/l10n/app_en.arb', import.meta.url), 'utf8'));
  assert.ok(viewer.includes(`<span>${arb.sessionRecordedBadge}</span>`));
  assert.ok(viewer.includes(`title="${arb.sessionRecordedTip}"`));
  assert.ok(viewer.includes(`notice('${arb.sessionRecordedTip}')`));
  assert.ok(viewer.includes(`notice(\`${arb.sessionRecordedOlder.replace('{host}', '${COMPUTER}')}\`)`));
  // Both ways in read the server's word on it.
  assert.ok(viewer.includes("sayRecording(res.headers.get('X-Periscope-Recording'))"));
  assert.ok(viewer.includes('sayRecording(m.recording)'));
});
