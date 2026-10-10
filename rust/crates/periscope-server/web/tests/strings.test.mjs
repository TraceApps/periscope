// The web's words are the app's: every t('key') here is in the shared table
// (tool/strings.py, from the app's app_en.arb), every key the table lists is
// used, and the ARB's plurals and placeholders come out as the app says them.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { STRINGS } from '../src/lib/strings.g.js';
import { t, format, andList } from '../src/lib/i18n.js';

const src = path.join(import.meta.dirname, '..', 'src');
const files = fs.readdirSync(src, { recursive: true }).filter((f) => /\.(svelte|js)$/.test(f)).map((f) => path.join(src, f));
const used = new Set();
for (const f of files) for (const m of fs.readFileSync(f, 'utf8').matchAll(/\bt\('([A-Za-z0-9]+)'/g)) used.add(m[1]);

test('every key the web uses is in the shared table', () => {
  const missing = [...used].filter((k) => !(k in STRINGS));
  assert.deepEqual(missing, []);
});

test('every key the shared table lists is used', () => {
  const listed = JSON.parse(fs.readFileSync(path.join(import.meta.dirname, '..', '..', '..', '..', '..', 'design', 'web-strings.json'), 'utf8'))
    .filter((k) => !k.startsWith('_'));
  assert.deepEqual(listed.filter((k) => !used.has(k)), []);
});

test('plurals and placeholders, as the app says them', () => {
  assert.equal(t('hostsCount', { count: 1 }), '1 computer');
  assert.equal(t('hostsCount', { count: 11 }), '11 computers');
  assert.equal(t('hostSharedBy', { owner: 'Jordan Lee' }), 'Shared by Jordan Lee');
  assert.equal(format('{n, plural, =0{none} =1{one} other{# of them}}', { n: 0 }), 'none');
  assert.equal(format('{n, plural, =0{none} =1{one} other{# of them}}', { n: 4 }), '4 of them');
  assert.equal(t('noSuchKey'), 'noSuchKey');
});

test('a list in a sentence, as the app joins it', () => {
  assert.equal(andList([]), '');
  assert.equal(andList(['Garage Pi']), 'Garage Pi');
  assert.equal(andList(['Garage Pi', 'Studio PC']), 'Garage Pi and Studio PC');
  assert.equal(t('wakeSentThrough', { names: andList(['Garage Pi', 'Studio PC', 'Media Server']) }), 'Sent through Garage Pi, Studio PC and Media Server.');
});
