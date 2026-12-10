// A folder's rows on every side: the web console's file-rows.js and the
// browser viewer's copy of it, against the cases the app's test reads too
// (design/file-rows-cases.json, test/file_rows_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as web from '../src/lib/file-rows.js';
import { ago } from '../src/lib/time.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/file-rows-cases.json', import.meta.url), 'utf8'));
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewerSource.slice(viewerSource.indexOf('// <file-rows>'), viewerSource.indexOf('// </file-rows>'));
const viewer = new Function(`${block}\nreturn { parseSort, nextSort, sortRows, fileIcon, crumbsOf, rowMeta, agoText, joinPath, parentPath };`)();
const sides = [['the web console', web], ['the viewer', viewer]];
const entries = cases.entries.map(([name, dir, size, modified]) => ({ name, dir, size, modified }));

for (const [side, rows] of sides) {
  test(`${side}: folders first, then the column chosen, ties by name`, () => {
    for (const [sort, want] of cases.sort) assert.deepEqual(rows.sortRows(entries, sort).map((e) => e.name), want, JSON.stringify(sort));
  });
  test(`${side}: a header click turns its column around or starts another`, () => {
    for (const [from, key, want] of cases.next) assert.deepEqual(rows.nextSort(from, key), want);
  });
  test(`${side}: a kept sort is read back, anything else is by name`, () => {
    for (const [text, want] of cases.parse) assert.deepEqual(rows.parseSort(text), want, text);
  });
  test(`${side}: a file has the icon of its kind`, () => {
    for (const [name, icon] of cases.icons) assert.equal(rows.fileIcon(name), icon, name);
  });
  test(`${side}: a path breaks into steps that open, Windows paths too`, () => {
    for (const [path, sep, want] of cases.crumbs) {
      const got = rows.crumbsOf(path);
      assert.equal(got.sep, sep, path);
      assert.deepEqual(got.crumbs.map((c) => [c.label, c.to]), want, path);
    }
  });
  test(`${side}: a name joins its folder in the folder's own spelling`, () => {
    for (const [dir, name, want] of cases.join) assert.equal(rows.joinPath(dir, name), want, `${dir} + ${name}`);
  });
  test(`${side}: a row says its size and age, a folder its age alone`, () => {
    const say = { bytes: (n) => `${n} B`, ago: () => 'then' };
    assert.equal(rows.rowMeta(entries[2], say), '3 B · then');
    assert.equal(rows.rowMeta(entries[0], say), 'then');
    assert.equal(rows.rowMeta(entries[6], say), '0 B');
  });
}

// The viewer's Up One Level and new names on a Windows computer: its own
// separator, its drive the top (it went to "/" from C:\Users\jay).
test("the viewer walks a Windows computer's folders the Windows way", () => {
  assert.equal(viewer.parentPath('C:\\Users\\jay'), 'C:\\Users');
  assert.equal(viewer.parentPath('C:\\Users'), 'C:\\');
  assert.equal(viewer.parentPath('C:\\'), 'C:\\');
  assert.equal(viewer.parentPath('/home/jay/'), '/home');
  assert.equal(viewer.parentPath('/home'), '/');
  assert.equal(viewer.parentPath('/'), '/');
  assert.equal(viewer.joinPath('C:\\Users', 'jay'), 'C:\\Users\\jay');
  assert.equal(viewer.joinPath('C:\\', 'Users'), 'C:\\Users');
  assert.equal(viewer.joinPath('/home', 'jay'), '/home/jay');
  assert.equal(viewer.joinPath('/', 'home'), '/home');
});

// The viewer's dates in the app's and the web console's words, not a clock
// time or a day (it said "2:12 AM" where they said "5 min ago").
test('the viewer says when a file changed as the web console does', () => {
  const now = Date.UTC(2026, 11, 10, 15, 0, 0);
  const s = now / 1000;
  for (const back of [10, 50, 300, 3599, 3600, 7200, 86400 + 3600, 3 * 86400, 9 * 86400, 400 * 86400]) {
    assert.equal(viewer.agoText(s - back, now), ago(s - back, false, now), `${back} s ago`);
  }
});

// The viewer draws what the list says: a linked folder its own way, a file
// by its kind, a folder that won't open with Try Again.
test("the viewer's rows and states use the shared rules", () => {
  assert.match(viewerSource, /row\(e\.dir \? \(e\.link \? 'folder-star' : 'folder'\) : fileIcon\(e\.name\)/);
  assert.match(viewerSource, /fail\.querySelector\('p'\)\.textContent = `Couldn't open \$\{to\}: \$\{e\.message\}`;/);
  assert.match(viewerSource, /<span>Try Again<\/span>/);
  assert.match(viewerSource, /rowMeta\(e, \{ bytes: formatBytes, ago: agoText \}\)/);
  assert.doesNotMatch(viewerSource, /function formatWhen/);
});
