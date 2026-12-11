// Draw's shared rules: the web console's draw.js (Share My Screen) and the
// browser viewer's copy of it, against the cases the app's test and the
// agent's read too (design/draw-cases.json).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as web from '../src/lib/draw.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/draw-cases.json', import.meta.url), 'utf8'));
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const begin = viewerSource.indexOf('// <draw-logic>');
const block = begin < 0 ? '' : viewerSource.slice(begin, viewerSource.indexOf('// </draw-logic>'));
const names = 'quantize, colorFor, startStroke, addPoint, endStroke, takeBatch, newBoard, applyDraw, strokeAlpha, pointAlpha, prune, nextChange, arrowHead';
const viewer = block ? new Function(`${block}\nreturn { ${names} };`)() : null;
const sides = [['the web console', web], ['the viewer', viewer]];

test('the viewer carries its copy', () => assert.ok(viewer, 'viewer.html has no <draw-logic> block'));

for (const [side, d] of sides) {
  if (!d) continue;
  test(`${side}: points are whole numbers from 0 to 10000`, () => {
    for (const [f, want] of cases.quantize) assert.equal(d.quantize(f), want, String(f));
  });
  test(`${side}: each person has their own color`, () => {
    for (const [name, want] of cases.color) assert.equal(d.colorFor(name), want, name);
  });
  test(`${side}: a stroke is sent in batches, an arrow or box whole`, () => {
    for (const [tool, steps, want] of cases.batches) {
      const st = d.startStroke(7, tool, '#e2b451');
      const got = [];
      for (const s of steps) {
        if (s === 'end') d.endStroke(st);
        else if (s === 'take') got.push(d.takeBatch(st));
        else d.addPoint(st, s[0], s[1]);
      }
      assert.deepEqual(got, want, JSON.stringify([tool, steps]));
    }
  });
  test(`${side}: strokes fade 4 s after they end, unless kept; undo and clear`, () => {
    for (const [steps, now, want] of cases.board) {
      const b = d.newBoard();
      for (const [at, from, m] of steps) d.applyDraw(b, m, from, at);
      d.prune(b, now);
      assert.deepEqual(b.strokes.map((s) => [s.from, s.id, Math.round(d.strokeAlpha(b, s, now) * 100)]), want, JSON.stringify([steps, now]));
    }
  });
  test(`${side}: a laser's trail fades in under a second`, () => {
    for (const [times, end, now, want] of cases.laser) {
      const s = { tool: 'laser', points: times.map((t) => [0, 0, t]), end };
      assert.deepEqual(times.map((_, i) => Math.round(d.pointAlpha(s, i, now) * 100)), want, JSON.stringify([times, end, now]));
    }
  });
  test(`${side}: when the board next changes by itself`, () => {
    for (const [steps, now, want] of cases.next) {
      const b = d.newBoard();
      for (const [at, from, m] of steps) d.applyDraw(b, m, from, at);
      assert.equal(d.nextChange(b, now), want, JSON.stringify([steps, now]));
    }
  });
  test(`${side}: an arrow's head points back along it`, () => {
    const [[x1, y1, ax, ay], [, , bx, by]] = d.arrowHead(0, 0, 100, 0, 4);
    assert.deepEqual([x1, y1], [100, 0]);
    assert.ok(ax < 100 && bx < 100 && ay * by < 0);
  });
}

test("the one drawing is named without their device (web's Help page)", () => {
  assert.equal(web.drawerName('Sam Rivera (Chrome on Linux)'), 'Sam Rivera');
  assert.equal(web.drawerName(' Jay '), 'Jay');
  assert.equal(web.drawerName(undefined), '');
});
