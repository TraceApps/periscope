// CSV as the app's csv.dart writes it (design/csv-cases.json,
// test/csv_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { csvField, csvDocument } from '../src/lib/csv.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/csv-cases.json', import.meta.url), 'utf8'));

test('a field: quoted when it has to be, and never a formula', () => {
  for (const [given, want] of cases.fields) assert.equal(csvField(given), want, JSON.stringify(given));
});

test('a whole file: the byte order mark, then CRLF lines', () => {
  for (const [rows, want] of cases.documents) assert.equal(csvDocument(rows), want, JSON.stringify(rows));
});
