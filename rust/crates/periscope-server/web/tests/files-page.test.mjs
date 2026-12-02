import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { KIND_ICONS } from '../src/lib/kinds.js';

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), 'utf8');

// The folder path starts at the top ("/"), as the app's breadcrumbs
// (files_screen.dart) and the viewer's: a "Home" first read as part of the
// path ("Home / home / sam").
test('the folder path starts at /, not at a Home that reads as part of it', () => {
  const s = src('lib/FileBrowser.svelte');
  assert.match(s, /\{#if !windows\}<button type="button" class="link" onclick=\{\(\) => load\('\/'\)\}>\/<\/button>\{\/if\}/);
  assert.doesNotMatch(s, /onclick=\{\(\) => load\(''\)\}>\{t\('filesHome'\)\}<\/button>/);
});

// A row stays one line on a phone: the name doesn't ask for 200 px before
// the menu, which then wrapped onto a line of its own.
test('a file row keeps its menu on its line', () => {
  const s = src('lib/FileBrowser.svelte');
  assert.doesNotMatch(s, /\.list li \{[^}]*flex-wrap: wrap/);
  assert.match(s, /\.name \{ flex: 1 1 0; min-width: 45%;/);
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
