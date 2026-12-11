// Restart and Reconnect on every side: the web console's restart.js and the
// browser viewer's copy of it, against the cases the app's test reads too
// (design/restart-cases.json, test/restart_wait_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as web from '../src/lib/restart.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/restart-cases.json', import.meta.url), 'utf8'));
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewerSource.slice(viewerSource.indexOf('// <restart-logic>'), viewerSource.indexOf('// </restart-logic>'));
const viewer = new Function(`${block}\nreturn { restartSteps, restartClock, restartElapsed, agentPowerTiles, tileAction, restartWaiting, restartPhaseNow };`)();
const sides = [['the web console', web], ['the viewer', viewer]];

for (const [side, r] of sides) {
  test(`${side}: the three steps for each phase`, () => {
    for (const [phase, want] of cases.steps) assert.deepEqual(r.restartSteps(phase || undefined), want, phase);
  });
  test(`${side}: the clock`, () => {
    for (const [s, want] of cases.clock) assert.equal(r.restartClock(s), want, String(s));
  });
  test(`${side}: counted on from the server's word, never back`, () => {
    for (const [e, at, now, want] of cases.elapsed) assert.equal(r.restartElapsed(e, at, now), want, JSON.stringify([e, at, now]));
  });
  test(`${side}: Power's tiles through the agent, Safe Mode where it can`, () => {
    for (const [d, want] of cases.tiles) assert.deepEqual(r.agentPowerTiles(d), want, JSON.stringify(d));
    assert.equal(r.tileAction('restart_normally'), 'restart');
    assert.equal(r.tileAction('restart_safe'), 'restart_safe');
  });
  test(`${side}: let go of by the server, back if online, late if not`, () => {
    for (const [restart, online, want] of cases.phase_now) assert.equal(r.restartPhaseNow(restart, online), want, JSON.stringify([restart, online]));
  });
  test(`${side}: waiting only while it shuts down or starts`, () => {
    assert.equal(r.restartWaiting(null), false);
    assert.equal(r.restartWaiting({ phase: 'shutting_down' }), true);
    assert.equal(r.restartWaiting({ phase: 'starting' }), true);
    assert.equal(r.restartWaiting({ phase: 'back' }), false);
    assert.equal(r.restartWaiting({ phase: 'late' }), false);
  });
}

test("the viewer's Restart waits in the session, and a drop asks the server first", () => {
  assert.match(viewerSource, /if \(r\.body\?\.restart\) \{ waitForRestart\(r\.body\.restart\); return; \}/);
  assert.match(viewerSource, /if \(!asked && await restartTakesOver\(\)\) return;/);
  assert.match(viewerSource, /const can = agentPowerTiles\(\{ \.\.\.d, online: true \}\);/);
});

test("the viewer: a definite end on a try ends the restart wait, a try not in yet waits on", () => {
  // Turned away, In Use (Connect Here), nobody answered, replaced: joinEnded.
  assert.match(viewerSource, /function joinEnded\(c, why, [^)]*\) \{\n {2}endRestartWait\(\);/);
  // No screen to share.
  assert.match(viewerSource, /line\.startsWith\('e screen '\)\) && \(conn === c \|\| pendingPc === pc\)\) \{\n {8}endRestartWait\(\);/);
  // Refused for good on a try.
  assert.match(viewerSource, /if \(e\?\.final\) \{\n {10}endRestartWait\(\);/);
  // Ending it stops the loop (its round moves on) and lifts the page.
  const fn = viewerSource.slice(viewerSource.indexOf('function endRestartWait()'));
  assert.match(fn, /^function endRestartWait\(\) \{\n {2}if \(!restartShown\(\)\) return;\n {2}restartRound\+\+;\n {2}restartEl\.hidden = true;\n\}/);
});

test("a restart the server let go of: the card says back only if it's online, and the viewer reads it the same", () => {
  const computers = readFileSync(new URL('../src/pages/Computers.svelte', import.meta.url), 'utf8');
  assert.match(computers, /if \(restartPhaseNow\(x\.restart, x\.online\) === 'back'\) toast\(t\('restartBack'/);
  assert.doesNotMatch(computers, /r === null\) toast/);
  assert.match(viewerSource, /r = d\.restart \?\? \{ \.\.\.r, phase: restartPhaseNow\(null, d\.online\) \};/);
});

test("the computer page's Safe Mode chip opens Power, as the app's", () => {
  const page = readFileSync(new URL('../src/pages/DeviceDetail.svelte', import.meta.url), 'utf8');
  assert.match(page, /\{#if d\.manage && !d\.temporary\}\n\s+<button class="safe-chip" type="button" title=\{t\('safeModeTip', \{ host: d\.name \}\)\} aria-label=\{t\('safeModeChip'\)\} onclick=\{power\}>/);
  const app = readFileSync(new URL('../../../../../lib/features/server/manage/computer_screen.dart', import.meta.url), 'utf8');
  assert.match(app, /SafeModeChip\(\n\s+host: d\['name'\] as String,\n\s+onTap: manage && !temporary \? \(\) => unawaited\(_power\(\)\) : null,/);
});

test("the viewer's Safe Mode chip: the server's word, as the app's", () => {
  // At load, whatever the computer's online state says (the app's _inSafeMode).
  assert.match(viewerSource, /showSafeMode\(d\?\.safe_mode === true\); \}\)/);
  assert.doesNotMatch(viewerSource, /showSafeMode\(d\?\.safe_mode === true && d\.online\)/);
  // Once back, the server's last word straight away, never the kind of
  // restart asked for (no flash), then asked again once showing.
  assert.match(viewerSource, /safeNow = d\.safe_mode === true;/);
  assert.match(viewerSource, /showSafeMode\(safeNow\);\n\s+await takeOver\(next\);\n\s+const d = await deviceNow\(\);\n\s+if \(d\) showSafeMode\(d\.safe_mode === true\);/);
  assert.doesNotMatch(viewerSource, /showSafeMode\(r\?\.safe === true\)/);
});
