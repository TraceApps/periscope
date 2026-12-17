// Pen Pressure in the browser viewer (its <pen-logic> block), against the
// cases the app's test and the agent read too (design/pen-cases.json,
// test/pen_logic_test.dart, periscope-stream's wire.rs). The web console's
// own sessions (RDP and VNC) have no pen: an agent's session is the viewer.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/pen-cases.json', import.meta.url), 'utf8'));
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewerSource.slice(viewerSource.indexOf('// <pen-logic>'), viewerSource.indexOf('// </pen-logic>'));
const viewer = new Function(`${block}\nreturn { PEN_MOST, penLine, penBatch, penMenu, penFromEvent };`)();
const near = (a, b) => Math.abs(a - b) < 0.001;

test('the most of a stroke a frame sends is the same everywhere', () => {
  assert.equal(viewer.PEN_MOST, cases.most);
});

test("a sample's line", () => {
  for (const [sample, want] of cases.line) assert.equal(viewer.penLine(sample), want, JSON.stringify(sample));
});

test("a frame's samples, thinned", () => {
  for (const [samples, most, want] of cases.batch) assert.deepEqual(viewer.penBatch(samples, most), want, JSON.stringify(samples));
});

test("More's Pen Pressure row", () => {
  for (const [input, want] of cases.menu) assert.deepEqual(viewer.penMenu(input), want, JSON.stringify(input));
});

test("a browser's pen event as a sample", () => {
  for (const [event, want] of cases.web) {
    const got = viewer.penFromEvent(event, 0.5, 0.5);
    for (const k of Object.keys(want)) {
      if (typeof want[k] === 'number') assert.ok(near(got[k], want[k]), `${k}: ${got[k]} for ${JSON.stringify(event)}`);
      else assert.equal(got[k], want[k], `${k} for ${JSON.stringify(event)}`);
    }
  }
});

test('the viewer offers Pen Pressure in More, by its own words', () => {
  assert.match(viewerSource, /label: 'Pen Pressure', icon: 'pen-nib'/);
  const arb = JSON.parse(readFileSync(new URL('../../../../../lib/l10n/app_en.arb', import.meta.url), 'utf8'));
  for (const key of ['sessionPenPressureOn', 'sessionPenPressureOff', 'penWhyWindows']) assert.ok(viewerSource.includes(arb[key]), key);
  for (const key of ['penWhyUpdate', 'penWhyUinput', 'penWhyOther']) assert.ok(viewerSource.includes(arb[key].replace('{host}', '${COMPUTER}')), key);
});

// The viewer's wirePen, with what it uses around it stood in for: a tab
// that's hidden draws no frames, so nothing queued for the next one goes.
function wiredPen() {
  const start = viewerSource.indexOf('function wirePen(');
  const end = viewerSource.indexOf('\nfunction wireInput(');
  const sent = [];
  const make = new Function('send', 'backlog', `
    let penSeen = false, penOn = true, viewOnly = false, cursor = null, pointerShown = false;
    const about = { pen: true }, limits = new Set();
    const captured = () => false, unmute = () => {}, drawPointer = () => {};
    const video = { setPointerCapture() {} };
    const pictureRect = () => ({ left: 0, top: 0, w: 1000, h: 500 });
    const requestAnimationFrame = () => {};
    ${block}
    ${viewerSource.slice(start, end)}
    return wirePen(send, backlog);`);
  return { pen: make((m) => sent.push(m), () => 0), sent };
}
const penEvent = (type, x, y, buttons, pressure = 0.5) => ({ type, pointerType: 'pen', clientX: x, clientY: y, buttons, pressure, preventDefault() {}, pointerId: 1 });

test('hidden mid-stroke, the pen is lifted at once, not on a frame that never comes', () => {
  const { pen, sent } = wiredPen();
  assert.equal(pen.takes(penEvent('pointerdown', 500, 250, 1)), true);
  assert.deepEqual(sent, [], 'a stroke waits for the next frame');
  pen.lift(true);
  // What was waiting, then out of range where it was: nothing left pressed.
  assert.equal(sent.length, 1);
  const lines = sent[0].split('\n');
  assert.match(lines[0], / 3$/);
  assert.equal(lines.at(-1), 'i 0.50000 0.50000 0 0 0 0 0');
  // Nothing near: nothing more said.
  pen.lift(true);
  assert.equal(sent.length, 1);
});

test("the stroke's pointer lost lifts only a touching pen", () => {
  const { pen, sent } = wiredPen();
  pen.takes(penEvent('pointermove', 100, 100, 0));
  // Hovering: a lost capture (it follows every pointerup) leaves it near.
  pen.lift(false);
  assert.deepEqual(sent, []);
  pen.takes(penEvent('pointerdown', 100, 100, 1));
  pen.lift(false);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].split('\n').at(-1), 'i 0.10000 0.20000 0 0 0 0 0');
});

test('the viewer lifts the pen as the page is hidden or left, and hides the row where only watching', () => {
  assert.match(viewerSource, /addEventListener\('lostpointercapture', e => \{ if \(e.pointerType === 'pen'\) pen.lift\(false\); \}\)/);
  assert.match(viewerSource, /window.addEventListener\('blur', \(\) => pen.lift\(true\)\)/);
  assert.match(viewerSource, /visibilitychange', \(\) => \{ if \(document.hidden\) pen.lift\(true\); \}\)/);
  // Before the page says it's out of sight ("p 1").
  assert.ok(viewerSource.indexOf('pen.lift(true); });') < viewerSource.indexOf("send(`p ${document.hidden ? 1 : 0}`)"));
  assert.match(viewerSource, /\|\| limits.has\('control'\)\) return \[\];/);
});
