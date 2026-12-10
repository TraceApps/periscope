// The browser viewer's Power: offered in More only to whoever manages the
// computer and never for a help session's (the server's rule, and the web
// console's page: d.manage && !d.temporary; the app's session menu, in
// test/session_power_test.dart); Escape closes it from inside; closed while
// it asks, a failure is said in a notice, not by opening it again.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const viewer = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const body = (name) => {
  const at = viewer.indexOf(`\nasync function ${name}(`);
  assert.ok(at >= 0, name);
  return viewer.slice(at, viewer.indexOf('\n}\n', at));
};

test('More offers Power only where it works', () => {
  assert.match(viewer, /\.\.\.\(mayPower \? \[\{ label: 'Power'/);
  assert.match(viewer, /mayPower = !!\(d\?\.manage && !d\.temporary\);/);
  assert.doesNotMatch(viewer, /signedIn && CONFIG\.device && !GUEST \? \[\{ label: 'Power'/);
});

test('Escape closes Power from inside it', () => {
  assert.match(viewer, /for \(const id of \['info', 'powerAsk'\]\) \{\n\s*document\.getElementById\(id\)\.addEventListener\('keydown', e => \{\n\s*if \(e\.key === 'Escape'\)/);
});

test('closed while asking, a failure is said, not opened again', () => {
  const power = body('openPower');
  assert.match(power, /const current = \(\) => opening === powerOpening && !box\.hidden;/);
  assert.match(power, /if \(!current\(\)\) \{ if \(opening === powerOpening\) notice\(why\); return; \}/);
  assert.match(power, /if \(!current\(\)\) return;/);
});
