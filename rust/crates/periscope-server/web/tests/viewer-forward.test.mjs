// The browser viewer's Port Forwarding (<forward-logic>): in More, beside
// Browse Files as in the app's (forward_logic.dart, test/forward_sheet_test.dart),
// shown off with why: a browser can't open a port on the device it runs on.
// Never in a help session, nor for a phone.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const viewer = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = (() => {
  const at = viewer.indexOf('// <forward-logic>');
  assert.ok(at >= 0);
  return viewer.slice(at, viewer.indexOf('\n}\n', at) + 3);
})();
const rowFor = (about, aboutHeard = true) => new Function('about', 'aboutHeard', `${block}; return forwardRow();`)(about, aboutHeard);

test('shown off, with where it is', () => {
  for (const forwards of ['local', 'lan', 'off', 'rights', undefined]) {
    const rows = rowFor({ id: 'arch', forwards });
    assert.equal(rows.length, 1, String(forwards));
    assert.equal(rows[0].label, 'Port Forwarding');
    assert.equal(rows[0].icon, 'arrows-left-right');
    assert.equal(rows[0].disabled, true);
    assert.equal(rows[0].hint, "Port Forwarding is in the Periscope app: a browser can't open a port on this device.");
  }
});

test('never in a help session, nor for a phone, nor before About (as the app)', () => {
  assert.deepEqual(rowFor({ forwards: 'help' }), []);
  assert.deepEqual(rowFor({ id: 'android' }), []);
  assert.deepEqual(rowFor({}, false), []);
});

test('in the files group, after Browse Files, as the app', () => {
  const browse = viewer.indexOf("label: 'Browse Files'");
  const forward = viewer.indexOf('...forwardRow(),');
  const game = viewer.indexOf("label: 'Game Mode'");
  assert.ok(browse > 0 && forward > browse && game > forward);
});
