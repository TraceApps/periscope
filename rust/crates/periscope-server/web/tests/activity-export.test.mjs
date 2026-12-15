// Export Activity as the app's activity_export.dart does it
// (design/activity-export-cases.json, test/activity_export_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { isoLocal, exportFileName, rangeSince, exportRow, exportCsv, exportJson, fetchAll } from '../src/lib/activity-export.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/activity-export-cases.json', import.meta.url), 'utf8'));

test('times in the viewer\'s zone, with its offset', () => {
  for (const [at, offset, want] of cases.times) assert.equal(isoLocal(at, offset), want, `${at} ${offset}`);
});

test('the file name, with whose it is', () => {
  for (const [given, want] of cases.names) assert.equal(exportFileName(given), want, JSON.stringify(given));
});

test('the ranges', () => {
  for (const [range, now, want] of cases.ranges) assert.equal(rangeSince(range, now), want, range);
});

test('a row reads as Activity does, any kind', () => {
  for (const [e, offset, want] of cases.rows) assert.deepEqual(exportRow(e, () => offset), want, e.kind);
});

test('the CSV and JSON files', () => {
  const [events, offset, want] = cases.csv;
  assert.equal(exportCsv(events, () => offset), want);
  const [jevents, joffset, jwant] = cases.json;
  assert.deepEqual(JSON.parse(exportJson(jevents, () => joffset)), jwant);
});

test('every page fetched, and an older server\'s pages cut and kept', async () => {
  for (const c of cases.fetch) {
    const asked = [];
    let i = 0;
    const got = await fetchAll(async (q) => { asked.push(q); return c.pages[i++]; }, c.filter, c.since);
    assert.deepEqual(asked, c.queries, c._);
    assert.deepEqual(got.map((e) => e.id), c.ids, c._);
  }
});

test('Cancel stops between pages', async () => {
  const stop = new AbortController();
  const seen = [];
  await assert.rejects(
    fetchAll(async () => { stop.abort(); return { events: [{ id: 2, at: 2 }], more: true }; }, { kinds: [], q: '' }, null, { signal: stop.signal, onProgress: (n) => seen.push(n) }),
    (e) => e.name === 'AbortError',
  );
  assert.deepEqual(seen, []);
});
