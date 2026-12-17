// node --test: the folder a shell reports, as the app's folderFromOsc7
// reads it (test/terminal_folder_test.dart has the same cases).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { folderFromOsc7 } from '../src/lib/terminal-folder.js';

test('reads the folder from an OSC 7 report', () => {
  assert.equal(folderFromOsc7('file://office/home/sam/My%20Files'), '/home/sam/My Files');
  assert.equal(folderFromOsc7('file:///tmp'), '/tmp');
  assert.equal(folderFromOsc7('nonsense'), null);
});
