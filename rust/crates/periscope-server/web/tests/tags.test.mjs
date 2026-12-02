// node --test: a tag is kept the same wherever it's typed (the app's
// test/clean_tag_test.dart and the server's hosts_bulk_tests hold these
// cases too).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { cleanTag, cleanTags, cleanTagsAll, tagSummary, MAX_TAGS } from '../src/lib/tags.js';

test("a tag is kept as a computer's is", () => {
  assert.equal(cleanTag('Web Server'), 'web-server');
  assert.equal(cleanTag('#lab'), 'lab');
  assert.equal(cleanTag('  v1.2_beta '), 'v1.2-beta');
  assert.equal(cleanTag('--edge--'), 'edge');
  assert.equal(cleanTag('Café'), 'café');
  assert.equal(cleanTag('a'.repeat(30)), 'a'.repeat(30));
  assert.equal(cleanTag('a'.repeat(50)), 'a'.repeat(40));
  // Two long tags alike in their first 24 stay two.
  assert.equal(cleanTags(['kitchen-and-living-room-left', 'kitchen-and-living-room-right']).length, 2);
  // Letters keep their combining marks: Devanagari, Thai.
  assert.equal(cleanTag('हिन्दी'), 'हिन्दी');
  assert.equal(cleanTag('ภาษาไทย'), 'ภาษาไทย');
  assert.equal(cleanTag('ห้องนั่งเล่น'), 'ห้องนั่งเล่น');
  // Symbols aren't letters.
  assert.equal(cleanTag('Ⓐb'), 'b');
  assert.equal(cleanTag('!!!'), '');
});

test('a host editor keeps each tag once, sorted, as many as a computer can have', () => {
  assert.deepEqual(cleanTags(['Home Lab', '#NAS', 'home lab', '!!!', ' ']), ['home-lab', 'nas']);
  assert.equal(cleanTags(Array.from({ length: 30 }, (_, i) => `t${String(i).padStart(2, '0')}`)).length, MAX_TAGS);
  assert.deepEqual(cleanTags(undefined), []);
  // All of them, for the editor to refuse past the limit with words.
  assert.equal(cleanTagsAll(Array.from({ length: 30 }, (_, i) => `t${i}`)).length, 30);
});

test('a bulk tag summary says what is true of all of them', () => {
  assert.equal(tagSummary(3, 3), 'all');
  assert.equal(tagSummary(1, 3), 'some');
  assert.equal(tagSummary(0, 3), 'none');
});
