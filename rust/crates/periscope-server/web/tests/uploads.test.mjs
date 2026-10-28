import { test } from 'node:test';
import assert from 'node:assert/strict';
import { hasSeparator, overLimit, watchTransfers, transfersGoing, mayLeave } from '../src/lib/uploads.js';

// The same cases as the app's test/file_names_test.dart (nameHasSeparator).
test('a name with a path separator is refused, as in the app', () => {
  for (const bad of ['a/b', 'a\\b', '/', '\\', '../x']) assert.equal(hasSeparator(bad), true, bad);
  for (const ok of ['report.pdf', 'New Folder', '.hidden', 'a:b']) assert.equal(hasSeparator(ok), false, ok);
});

test('a file over the limit is refused before sending', () => {
  const most = 100 * 1024 * 1024;
  assert.equal(overLimit(150 * 1024 * 1024, most), true);
  assert.equal(overLimit(most, most), false);
  assert.equal(overLimit(5, null), false);
});

test('leaving asks only while something is on its way', () => {
  let going = true;
  const asked = [];
  const forget = watchTransfers(() => going);
  assert.equal(transfersGoing(), true);
  assert.equal(mayLeave('Leave?', (m) => { asked.push(m); return false; }), false);
  assert.deepEqual(asked, ['Leave?']);
  going = false;
  assert.equal(mayLeave('Leave?', () => assert.fail('asked with nothing going')), true);
  going = true;
  forget();
  assert.equal(transfersGoing(), false);
});
