// Follow Remote Cursor and Follow Remote Window Focus in the browser viewer
// (the web console's agent sessions are it), against the cases the app's
// test reads too (design/follow-cases.json, test/follow_logic_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/follow-cases.json', import.meta.url), 'utf8'));
const viewer = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewer.slice(viewer.indexOf('// <follow-logic>'), viewer.indexOf('// </follow-logic>'));
const v = new Function(`${block}\nreturn { FOLLOW_SETTLE, FOLLOW_PAUSE, followParse, followNew, followReport, followPicked, followMoved, followDecide, followDue };`)();

test('the timings are the shared ones', () => {
  assert.equal(v.FOLLOW_SETTLE, cases.settle);
  assert.equal(v.FOLLOW_PAUSE, cases.pause);
});

test("the agent's F line", () => {
  for (const [line, want] of cases.parse) {
    const got = v.followParse(line);
    assert.deepEqual(got && [got.cursor, got.focus], want, line);
  }
});

for (const run of cases.runs) {
  test(run.name, () => {
    const f = v.followNew();
    for (const step of run.steps) {
      const [kind, at] = step;
      if (kind === 'report') v.followReport(f, at, step[2], step[3]);
      else if (kind === 'pick') v.followPicked(f, at);
      else if (kind === 'move') v.followMoved(f);
      else if (kind === 'decide') assert.equal(v.followDecide(f, at, { ...run.options, ...step[2] }), step[3], JSON.stringify(step));
      else if (kind === 'due') assert.equal(v.followDue(f, at, { ...run.options, ...step[2] }), step[3], JSON.stringify(step));
    }
  });
}

test('the viewer follows through its own monitor switch, and pauses on a pick by hand', () => {
  assert.match(viewer, /else if \(line\.startsWith\('F '\)\) followHeard\(line\);/);
  assert.match(viewer, /function pickScreen\(n\) \{\n\s*followPicked\(follow, performance\.now\(\)\);/);
});

test("the viewer's words are the app's", () => {
  const arb = JSON.parse(readFileSync(new URL('../../../../../lib/l10n/app_en.arb', import.meta.url), 'utf8'));
  for (const key of ['sessionFollowCursor', 'sessionFollowFocus', 'sessionFollowOneMonitor', 'sessionFollowCursorCant', 'sessionFollowFocusCant']) {
    assert.ok(viewer.includes(`'${arb[key]}'`) || viewer.includes(`"${arb[key]}"`), key);
  }
  assert.ok(viewer.includes(arb.sessionFollowUpdate.replace('{host}', '${COMPUTER}')), 'sessionFollowUpdate');
});

test('the rows: under the monitors, only with more than one, a checkbox each', () => {
  assert.match(viewer, /\.\.\.followRows\(\),\n\]\)\);/);
  assert.match(viewer, /if \(monitorList\.length < 2\) return \[\];/);
  assert.match(viewer, /row\.toggle \? 'menuitemcheckbox' : 'menuitemradio'/);
});
