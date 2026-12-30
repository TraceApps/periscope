import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { KIND_ICONS } from '../src/lib/kinds.js';

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), 'utf8');

// The folder path's steps come from the shared crumbsOf (file-rows.js,
// file_rows.dart, the viewer's copy): "/" first on a Unix host, the drive
// on Windows, each step opening its folder; no "Home" read as part of it.
test('the folder path comes from the shared steps, every one opening', () => {
  const s = src('lib/FileBrowser.svelte');
  assert.match(s, /const crumbs = \$derived\(crumbsOf\(path\)\.crumbs\);/);
  assert.doesNotMatch(s, /onclick=\{\(\) => load\(''\)\}>\{t\('filesHome'\)\}<\/button>/);
});

// A row stays one line: the name gives way before the menu, which then
// wrapped onto a line of its own.
test('a file row keeps its menu on its line', () => {
  const s = src('lib/FileBrowser.svelte');
  assert.doesNotMatch(s, /\.row \{[^}]*flex-wrap: wrap/);
  assert.match(s, /\.name \{ flex: 1 1 0; min-width: 0;/);
});

// A desktop host on the Files page: its own kind's icon and how its files
// are reached, as the app's Files page says it.
test('a desktop host on Files says its files go over SSH', () => {
  const s = src('pages/Files.svelte');
  assert.match(s, /KIND_ICONS\[h\.protocol\]/);
  assert.match(s, /t\('filesHomeOverSsh', \{ address: h\.address \}\)/);
  assert.equal(KIND_ICONS.rdp, 'desktop-tower');
  assert.equal(KIND_ICONS.vnc, 'monitor-play');
});

// Shared Files in a session: Delete asks first with the file named, and a
// delete that fails says why (the app's shared_files_sheet.dart the same);
// a file going in is the file browser's transfer row; each file can be
// saved, and the list refreshed, as in the app.
test("a session's Shared Files asks before Delete and rows its transfers", () => {
  const s = src('pages/Screen.svelte');
  assert.match(s, /onclick=\{\(\) => \(deleting = f\.name\)\}/);
  assert.match(s, /<Modal title=\{t\('filesDeleteFileTitle'\)\}/);
  assert.match(s, /t\('filesDeleteFileBody', \{ name: deleting, host: t\('sessionSharedFiles'\) \}\)/);
  // As notices: the list's own line is cleared by the next look at the list.
  assert.match(s, /say\(t\('filesDeleteFailed', \{ error: e\.message \}\)\)/);
  assert.match(s, /say\(t\('sharedAddFailed', \{ name: sendNames\.get\(file\) \?\? file\.name, error \}\)\)/);
  assert.equal(s.match(/driveError = /g).length, 3, 'only declared, cleared and set by loading the list');
  assert.match(s, /<TransferRow name=\{sending\.name\} state="going"/);
  assert.match(s, /aria-label=\{t\('sharedSave'\)\}/);
  assert.match(s, /aria-label=\{t\('sharedRefresh'\)\} onclick=\{loadFiles\}/);
  assert.doesNotMatch(s, /onclick=\{\(\) => removeFile\(f\.name\)\}/);
});

// Windows-ness from the path's shape, the shared rule (file-rows.js), so a
// Linux folder named a\b is joined and walked up with slashes.
test('the file browser joins and walks up by the shared path rule', () => {
  const s = src('lib/FileBrowser.svelte');
  assert.match(s, /const windows = \$derived\(crumbsOf\(path\)\.sep === '\\\\'\);/);
  assert.match(s, /const join = joinPath;/);
  assert.doesNotMatch(s, /\/\^\[A-Za-z\]:\|\\\\\//);
});
