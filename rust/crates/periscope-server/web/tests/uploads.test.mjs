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
  for (const p of ['/home/jo', '/', '/Cellar/x', '', null, '/mnt/c:/x', '/home/a\\b']) assert.equal(isWindowsPath(p), false, String(p));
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

// The viewer's Choose Where to Save for files copied on the computer: a
// folder chosen here is written into as the browser's File System Access
// does it (a file made at once by getFileHandle, its bytes in place only on
// close), with the same cases as the app's test/agent_files_test.dart.
const saveBlock = viewerSource.slice(viewerSource.indexOf('// <save-into>'), viewerSource.indexOf('// </save-into>'));
const saveInto = new Function(`${viewerBlock}\n${saveBlock}\nreturn { freeNames, writeInto, innerNames, folderAt, safeFileName };`)();
class FakeFolder {
  kind = 'directory';
  items = new Map();
  async *entries() { for (const [name, item] of this.items) yield [name, item]; }
  async getDirectoryHandle(name, { create = false } = {}) {
    if (!this.items.has(name)) { if (!create) throw new Error('NotFoundError'); this.items.set(name, new FakeFolder()); }
    if (this.items.get(name).kind !== 'directory') throw new Error('TypeMismatchError');
    return this.items.get(name);
  }
  async getFileHandle(name, { create = false } = {}) {
    if (!this.items.has(name)) { if (!create) throw new Error('NotFoundError'); this.items.set(name, { kind: 'file', text: '' }); }
    const file = this.items.get(name);
    return {
      async createWritable() {
        let swap = '';
        return { async write(b) { swap += b; }, async close() { file.text = swap; }, async abort() { swap = ''; } };
      },
    };
  }
  // As the browser's: a folder with something in it isn't removed unasked.
  async removeEntry(name, { recursive = false } = {}) {
    if (this.items.get(name)?.items?.size && !recursive) throw new Error('InvalidModificationError');
    this.items.delete(name);
  }
  file(name, text) { this.items.set(name, { kind: 'file', text }); return this; }
}

test("the viewer: a name already in the chosen folder gets the next free one, never written over", async () => {
  const root = new FakeFolder().file('report.pdf', "the person's own").file('report (2).pdf', 'an older copy');
  root.items.set('Photos', new FakeFolder().file('a.jpg', 'mine'));
  const tops = await saveInto.freeNames(root, ['report.pdf', 'Photos', 'report.pdf', 'notes.txt']);
  assert.deepEqual(tops, ['report (3).pdf', 'Photos (2)', 'report (4).pdf', 'notes.txt']);
  await saveInto.writeInto(root, [tops[0]], async out => out.write('from the computer'));
  await saveInto.writeInto(root, [tops[1], 'a.jpg'], async out => out.write('theirs'));
  assert.equal(root.items.get('report.pdf').text, "the person's own");
  assert.equal(root.items.get('report (2).pdf').text, 'an older copy');
  assert.equal(root.items.get('Photos').items.get('a.jpg').text, 'mine');
  assert.equal(root.items.get('report (3).pdf').text, 'from the computer');
  assert.equal(root.items.get('Photos (2)').items.get('a.jpg').text, 'theirs');
  // A Windows or Mac disk ignores capitals: so do the names picked.
  assert.deepEqual(await saveInto.freeNames(new FakeFolder().file('Notes.TXT', ''), ['notes.txt']), ['notes (2).txt']);
});

test("the viewer: names inside a folder that are one name but for capitals each get a free one", async () => {
  // As the app's test: README and readme are one file on a Windows or Mac
  // disk; a file and a folder of one name too.
  assert.deepEqual(saveInto.innerNames(['README', 'readme', 'Sub', 'sub', 'a.txt', 'A.TXT', 'a (2).txt']),
    ['README', 'readme (2)', 'Sub', 'sub (2)', 'a.txt', 'A (2).TXT', 'a (2) (2).txt']);
});

// The app's safeFileName and AgentFiles.savedName are held to the same
// cases (test/file_names_test.dart, test/agent_files_test.dart).
const nameCases = JSON.parse(readFileSync(new URL('../../../../../design/file-name-cases.json', import.meta.url), 'utf8'));
test('the viewer: names from the computer are made safe as in the app', () => {
  for (const [name, saved] of nameCases.safe) assert.equal(saveInto.safeFileName(name), saved, JSON.stringify(name));
});

test('the viewer: names made safe, then each given a free one, as in the app', async () => {
  for (const [names, saved] of nameCases.free) {
    assert.deepEqual(saveInto.innerNames(names), saved, JSON.stringify(names));
    assert.deepEqual(await saveInto.freeNames(new FakeFolder(), names), saved, JSON.stringify(names));
  }
  // Into a folder that has the safe name already.
  assert.deepEqual(await saveInto.freeNames(new FakeFolder().file('a_b', ''), ['a:b']), ['a_b (2)']);
});

test("the viewer: Cancel part way removes only the transfer's own file", async () => {
  const root = new FakeFolder().file('movie.mkv', "the person's own");
  const [name] = await saveInto.freeNames(root, ['movie.mkv']);
  await assert.rejects(saveInto.writeInto(root, [name], async out => { out.write('part'); throw new Error('Canceled'); }), /Canceled/);
  assert.deepEqual([...root.items.keys()], ['movie.mkv']);
  assert.equal(root.items.get('movie.mkv').text, "the person's own");
});

test("the viewer: Cancel before a file is in leaves none of the folders made for it, as the app", async () => {
  const root = new FakeFolder();
  await saveInto.writeInto(root, ['Photos', '2024', 'July', 'b.jpg'], async out => out.write('saved'));
  await assert.rejects(saveInto.writeInto(root, ['Photos', '2024', 'June', 'Deep', 'a.jpg'], async out => { out.write('part'); throw new Error('Canceled'); }), /Canceled/);
  const year = root.items.get('Photos').items.get('2024');
  assert.deepEqual([...year.items.keys()], ['July']);
  assert.equal(year.items.get('July').items.get('b.jpg').text, 'saved');
  // A save's first file stopped: nothing it made stays.
  const other = new FakeFolder().file('mine.txt', 'mine');
  await assert.rejects(saveInto.writeInto(other, ['Docs', 'a.txt'], async () => { throw new Error('Canceled'); }), /Canceled/);
  assert.deepEqual([...other.items.keys()], ['mine.txt']);
  // An empty folder, made (with its folders) once the files are in.
  const { made } = await saveInto.folderAt(root, ['Photos', 'Empty', 'Inner']);
  assert.equal(made.length, 2);
  assert.equal(root.items.get('Photos').items.get('Empty').items.get('Inner').kind, 'directory');
});

test("the viewer: a folder slower than the connection holds the computer back, and the file comes out whole", async () => {
  // A disk that takes each part only when let: what's sent piles up until
  // the computer is asked to hold on, and goes on once it's written.
  const root = new FakeFolder();
  const gates = [];
  const original = root.getFileHandle.bind(root);
  root.getFileHandle = async (name, o) => {
    const h = await original(name, o);
    return { async createWritable() { const w = await h.createWritable(); return { ...w, write: (b) => new Promise((go) => gates.push(() => { w.write(b).then(go); })) }; } };
  };
  const said = [];
  const part = 'x'.repeat(1 << 20);
  let sent = 0;
  const saving = saveInto.writeInto(root, ['big.bin'], async (out) => {
    out.watch({ canPause: true, flow: (paused) => said.push(paused ? 'pause' : 'resume'), fail: () => assert.fail('failed') });
    // 12 MB, as fast as it comes.
    for (let i = 0; i < 12; i++) { out.write(part); sent++; }
  });
  await new Promise((r) => setTimeout(r, 0));
  assert.deepEqual(said, ['pause'], 'held on once 8 MB waits');
  // The disk catches up, a part at a time.
  while (gates.length || said.at(-1) !== 'resume') { const g = gates.shift(); if (!g) break; g(); await new Promise((r) => setTimeout(r, 0)); }
  await saving;
  assert.deepEqual(said, ['pause', 'resume']);
  assert.equal(sent, 12);
  assert.equal(root.items.get('big.bin').text.length, 12 << 20);
});

test("the viewer: a computer that can't hold on stops a save into a folder that falls too far behind, nothing half kept", async () => {
  // Parts arriving all at once, faster than any write goes: past what may
  // wait in the tab, it's given up (and its folder, made for it, goes).
  const root = new FakeFolder().file('mine.txt', 'mine');
  let why = null;
  const part = 'x'.repeat(16 << 20);
  await assert.rejects(saveInto.writeInto(root, ['Big', 'big.bin'], async (out) => {
    out.watch({ canPause: false, fail: (w) => { why = w; } });
    for (let i = 0; i < 17 && !why; i++) out.write(part);
    if (why) throw new Error('Canceled');
  }), /Canceled/);
  assert.match(why, /faster than this device can save it/);
  assert.deepEqual([...root.items.keys()], ['mine.txt']);
});
