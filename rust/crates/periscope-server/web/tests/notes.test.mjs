// Leave a Note in the web console (notes.js) and the browser viewer (its
// <note-logic> block), against the cases the app's test reads too
// (design/note-cases.json, test/note_logic_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { NOTE_MOST, noteCheck, noteState, noteGapKey } from '../src/lib/notes.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/note-cases.json', import.meta.url), 'utf8'));
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewerSource.slice(viewerSource.indexOf('// <note-logic>'), viewerSource.indexOf('// </note-logic>'));
const viewer = new Function(`${block}\nreturn { NOTE_MOST, noteMenu, noteCheck };`)();
const arb = JSON.parse(readFileSync(new URL('../../../../../lib/l10n/app_en.arb', import.meta.url), 'utf8'));
const text = (s) => s.replace(/@@(\d+)/g, (_, n) => 'x'.repeat(Number(n)));

test('the cap is the same everywhere', () => {
  assert.equal(NOTE_MOST, cases.most);
  assert.equal(viewer.NOTE_MOST, cases.most);
});

test("the viewer's More row", () => {
  for (const [input, want] of cases.menu) assert.deepEqual(viewer.noteMenu(input), want, JSON.stringify(input));
});

for (const [side, check] of [['the web console', noteCheck], ['the viewer', viewer.noteCheck]]) {
  test(`${side}: what may be left`, () => {
    for (const [given, want] of cases.check) assert.equal(check(text(given)), want, given);
  });
}

test("how each note's doing", () => {
  for (const [note, want] of cases.state) assert.equal(noteState(note), want, JSON.stringify(note));
});

test("what the computer's page says of its agent, in the app's words", () => {
  for (const [agent, want] of cases.gap) {
    const key = noteGapKey(agent);
    assert.equal(key, want, String(agent));
    if (key) assert.ok(arb[key], key);
  }
});
