// A computer's Notes dialog (on a phone) closes only once the notes saved:
// one that didn't stays open with why inside it, the notes as typed, as the
// app's (test/manage_screens_test.dart).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const page = readFileSync(new URL('../src/pages/DeviceDetail.svelte', import.meta.url), 'utf8');
const dialog = page.slice(page.indexOf("{#if notesDraft !== null && d}"));

test('save says whether it saved', () => {
  assert.match(page, /return ok;\n  \}/);
  assert.match(page, /if \(await save\('notes', notesDraft, null, true\)\) close\(true\);/);
});

test('the dialog closes only through the checked save, and says why not', () => {
  assert.doesNotMatch(dialog, /await save\('notes', notesDraft\); close\(true\);/);
  assert.equal(dialog.match(/onclick=\{\(\) => saveNotes\(close\)\}/g)?.length, 2);
  assert.match(dialog, /\{#if notesError\}<p class="error" role="alert">\{notesError\}<\/p>\{\/if\}/);
});
