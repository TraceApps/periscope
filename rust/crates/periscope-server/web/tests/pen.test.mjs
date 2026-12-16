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
