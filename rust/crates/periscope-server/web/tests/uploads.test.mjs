import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { hasSeparator, overLimit, watchTransfers, transfersGoing, mayLeave, folderNames, uploadConflicts, isWindowsPath } from '../src/lib/uploads.js';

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

// The browser viewer is one page and can't import uploads.js: its own copy
// of the two (between its upload-conflicts marks) is run through the same
// cases.
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const viewerBlock = viewerSource.slice(viewerSource.indexOf('// <upload-conflicts>'), viewerSource.indexOf('// </upload-conflicts>'));
const viewer = new Function(`${viewerBlock}\nreturn { folderNames, uploadConflicts, isWindowsPath };`)();
const both = [['the web console', { folderNames, uploadConflicts, isWindowsPath }], ['the viewer', viewer]];

// The same cases as the app's test/upload_conflicts_test.dart.
for (const [side, { folderNames, uploadConflicts, isWindowsPath }] of both) {
test(`${side}: a Windows computer's folder, however its path is spelled, ignores capitals`, () => {
  // /C:/Users/jo is how Windows OpenSSH's SFTP gives it.
  for (const p of ['C:\\Users\\jo', 'C:/Users/jo', '/C:/Users/jo', '/c:/', '\\\\nas\\share']) assert.equal(isWindowsPath(p), true, p);
  for (const p of ['/home/jo', '/', '/Cellar/x', '', null, '/mnt/c:/x']) assert.equal(isWindowsPath(p), false, String(p));
  const taken = folderNames([{ name: 'Report.pdf' }], isWindowsPath('/C:/Users/jo'));
  assert.equal(taken.has('report.pdf'), true);
  assert.equal(taken.free('report.pdf'), 'report (2).pdf');
});

test(`${side}: a rename onto its own name in other capitals is its own; onto another's is not`, () => {
  const windows = folderNames([{ name: 'report.pdf' }, { name: 'Notes.txt' }], true);
  assert.equal(windows.takenBy('Report.pdf', 'report.pdf'), false);
  assert.equal(windows.takenBy('notes.txt', 'report.pdf'), true);
  assert.equal(windows.takenBy('notes.txt'), true);
  assert.equal(windows.takenBy('new.txt', 'report.pdf'), false);
  // Where capitals tell names apart, A.txt is another file.
  const linux = folderNames([{ name: 'a.txt' }, { name: 'A.txt' }], false);
  assert.equal(linux.takenBy('A.txt', 'a.txt'), true);
  assert.equal(linux.takenBy('a.txt', 'a.txt'), false);
  assert.equal(linux.takenBy('b.txt', 'a.txt'), false);
});

test(`${side}: a name nothing in the folder has, as the app picks it`, () => {
  const taken = folderNames([{ name: 'report.pdf' }, { name: 'report (2).pdf' }, { name: 'notes' }, { name: '.bashrc' }, { name: 'a.tar.gz' }, { name: 'Photos', dir: true }]);
  assert.equal(taken.free('new.txt'), 'new.txt');
  assert.equal(taken.free('report.pdf'), 'report (3).pdf');
  assert.equal(taken.free('notes'), 'notes (2)');
  assert.equal(taken.free('.bashrc'), '.bashrc (2)');
  assert.equal(taken.free('a.tar.gz'), 'a.tar (2).gz');
  assert.equal(taken.has('REPORT.PDF'), false);
  assert.equal(taken.isFolder('Photos'), true);
  const windows = folderNames([{ name: 'Report.pdf' }], true);
  assert.equal(windows.has('report.PDF'), true);
  assert.equal(windows.free('report.pdf'), 'report (2).pdf');
});

test(`${side}: a taken name is asked about; nothing is replaced unasked`, async () => {
  const asked = [];
  const answers = [{ choice: 'keepBoth', rest: false }, { choice: 'replace', rest: false }, null, { choice: 'skip', rest: true }];
  const c = uploadConflicts(async (q) => { asked.push(q); return answers.shift(); });
  const taken = folderNames([{ name: 'a.txt' }, { name: 'b.txt' }, { name: 'c.txt' }, { name: 'd.txt' }, { name: 'e.txt' }]);
  assert.equal(await c.nameFor('new.txt', taken, true), 'new.txt');
  assert.equal(asked.length, 0);
  assert.equal(await c.nameFor('a.txt', taken, true), 'a (2).txt');
  assert.deepEqual(asked[0], { name: 'a.txt', other: 'a (2).txt', canReplace: true, more: true });
  assert.equal(await c.nameFor('b.txt', taken, true), 'b.txt');
  // Put away without an answer: skipped, and the next is asked again.
  assert.equal(await c.nameFor('c.txt', taken, true), null);
  assert.equal(await c.nameFor('d.txt', taken, true), null);
  // "Do the Same for the Rest": no more questions.
  assert.equal(await c.nameFor('e.txt', taken, false), null);
  assert.equal(asked.length, 4);
  assert.equal(c.skipped, 3);
  // The same name twice in one send: the second is asked about too.
  const two = uploadConflicts(async () => ({ choice: 'keepBoth', rest: true }));
  const empty = folderNames([]);
  assert.equal(await two.nameFor('x.txt', empty, true), 'x.txt');
  assert.equal(await two.nameFor('x.txt', empty, false), 'x (2).txt');
  assert.equal(await two.nameFor('x.txt', empty, false), 'x (3).txt');
});

test(`${side}: Replace for the rest still asks about a folder in the way`, async () => {
  const asked = [];
  const c = uploadConflicts(async (q) => { asked.push(q); return asked.length === 1 ? { choice: 'replace', rest: true } : { choice: 'keepBoth', rest: false }; });
  const taken = folderNames([{ name: 'a' }, { name: 'b', dir: true }, { name: 'c' }]);
  assert.equal(await c.nameFor('a', taken, true), 'a');
  assert.equal(await c.nameFor('b', taken, true), 'b (2)');
  assert.equal(asked[1].canReplace, false);
  assert.equal(await c.nameFor('c', taken, false), 'c');
  assert.equal(asked.length, 2);
});
}
