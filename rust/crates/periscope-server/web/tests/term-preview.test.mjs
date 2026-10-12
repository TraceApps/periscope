// node --test: an SSH card's last terminal screen, as the app keeps it
// (test/terminal_snapshot_test.dart uses the same screens).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { snapshot, promptParts } from '../src/lib/term-preview.js';

test('the screen is kept right-trimmed, without the blank lines under it', () => {
  assert.equal(snapshot(['pi@garage:~$ uptime   ', ' 10:02 up 3 days', 'pi@garage:~$ ', '', '  ']), 'pi@garage:~$ uptime\n 10:02 up 3 days\npi@garage:~$');
  assert.equal(snapshot(['', '   ']), null);
});

test('only the last fourteen lines', () => {
  const lines = Array.from({ length: 20 }, (_, i) => `line ${i + 1}`);
  const kept = snapshot(lines).split('\n');
  assert.equal(kept.length, 14);
  assert.equal(kept[0], 'line 7');
  assert.equal(kept[13], 'line 20');
});

test('a prompt splits into who, where and the rest', () => {
  assert.deepEqual(promptParts('pi@garage:~/logs$ tail -f app.log'), { who: 'pi@garage', where: ':~/logs$', rest: ' tail -f app.log' });
  assert.equal(promptParts('just output'), null);
});
