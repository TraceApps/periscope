// node --test: a mouse on a desktop (pointer-edge.js), held to the app's
// cases (design/edge-scroll-cases.json, test/desktop_view_test.dart). The
// browser viewer is one page and can't import pointer-edge.js: its copy
// (between the pointer-edge marks) is run through the same cases.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { edgeMargin, edgePush, pointsAsMouse } from '../src/lib/pointer-edge.js';
import { DesktopView } from '../src/lib/desktop-view.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/edge-scroll-cases.json', import.meta.url), 'utf8'));
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewerSource.slice(viewerSource.indexOf('// <pointer-edge>'), viewerSource.indexOf('// </pointer-edge>'));
const viewer = new Function(`${block}\nreturn { edgeMargin, edgePush, pointsAsMouse };`)();
const ours = readFileSync(new URL('../src/lib/pointer-edge.js', import.meta.url), 'utf8');
const both = [['the web console', { edgeMargin, edgePush, pointsAsMouse }], ['the viewer', viewer]];
const screen = readFileSync(new URL('../src/pages/Screen.svelte', import.meta.url), 'utf8');

const near = (a, b, d = 0.001) => assert.ok(Math.abs(a - b) <= d, `${a} is not about ${b}`);

test("the viewer's copy is the web console's, word for word", () => {
  assert.ok(block.length > 100);
  assert.equal(block, ours.slice(ours.indexOf('// <pointer-edge>'), ours.indexOf('// </pointer-edge>')));
});

for (const [side, k] of both) {
  for (const c of cases.push) {
    test(`${c.name} (${side})`, () => {
      const p = k.edgePush(c.at[0], c.at[1], c.area[0], c.area[1], c.dt);
      near(p.x, c.push[0]);
      near(p.y, c.push[1]);
    });
  }

  test(`a touchpad hovering is a mouse, a finger is not (${side})`, () => {
    // Chrome on Android: a keyboard cover's touchpad moves as touch, no button.
    assert.equal(k.pointsAsMouse({ pointerType: 'touch', buttons: 0 }, false), true);
    // A finger on the screen, down and dragging.
    assert.equal(k.pointsAsMouse({ pointerType: 'touch', buttons: 1 }, true), false);
    assert.equal(k.pointsAsMouse({ pointerType: 'touch', buttons: 0 }, true), false);
    assert.equal(k.pointsAsMouse({ pointerType: 'touch', buttons: 1 }, false), false);
    assert.equal(k.pointsAsMouse({ pointerType: 'mouse', buttons: 0 }, false), true);
    assert.equal(k.pointsAsMouse({ pointerType: 'mouse', buttons: 1 }, false), true);
    assert.equal(k.pointsAsMouse({ pointerType: 'pen', buttons: 0 }, false), false);
  });

  for (const c of cases.pointers) {
    test(`pointer: ${c.name} (${side})`, () => {
      assert.equal(k.pointsAsMouse({ pointerType: c.type, buttons: c.buttons }, false), c.mouse);
    });
  }
}

for (const c of cases.scroll) {
  test(`the desktop view: ${c.name}`, () => {
    const v = new DesktopView({ width: c.remote[0], height: c.remote[1] }, { width: c.area[0], height: c.area[1] });
    v.setZoom(c.zoom);
    v.centerOn(c.center[0], c.center[1]);
    assert.equal(v.edgeScroll(c.at[0], c.at[1], c.dt), c.moved);
    near(v.origin.x, c.origin[0]);
    near(v.origin.y, c.origin[1]);
    const under = v.toRemote(c.at[0], c.at[1]);
    near(under.x, c.under[0]);
    near(under.y, c.under[1]);
  });
}

test('zoomed in, the pointer moves one to one over what shows', () => {
  const v = new DesktopView({ width: 1920, height: 1080 }, { width: 1280, height: 720 });
  v.setZoom(4);
  v.centerOn(960, 540);
  const before = { ...v.origin };
  const a = v.toRemote(400, 360), b = v.toRemote(500, 360);
  // 100 viewer pixels at 8/3 viewer pixels a desktop pixel.
  near(b.x - a.x, 37.5);
  assert.equal(v.edgeScroll(500, 360, 0.016), false);
  assert.deepEqual(v.origin, before);
  assert.equal('followPointer' in v, false);
});

test('the web desktop page and the viewer use them', () => {
  assert.match(screen, /import \{ pointsAsMouse \} from '\.\.\/lib\/pointer-edge\.js';/);
  assert.match(screen, /view\.edgeScroll\(/);
  assert.doesNotMatch(screen, /followPointer/);
  assert.match(viewerSource, /pointsAsMouse\(e, touched\.has\(e\.pointerId\)\)/);
  assert.match(viewerSource, /edgePush\(/);
});

test('the toolbar over the top edge keeps the edge going, on the web desktop page and in the viewer', () => {
  // The edge state is only let go when the pointer leaves for something
  // that isn't the toolbar, its tab or the Special Keys bar.
  assert.match(screen, /onpointerleave=\{\(e\) => \{ if \(!barUnder\(e\.relatedTarget\)\) edgeAt = null; \}\}/);
  assert.match(screen, /const barUnder = \(el\) => !!el\?\.closest\?\.\('\.viewer \.bar, \.viewer \.tab, \.viewer \.keybar'\);/);
  assert.match(screen, /node\.addEventListener\('pointermove', barEdgeMove\);/);
  assert.match(screen, /onpointermove=\{barEdgeMove\}/);
  assert.match(viewerSource, /const barUnder = el => !!el\?\.closest\?\.\('#bar, #tab, #keybar'\);/);
  assert.match(viewerSource, /video\.addEventListener\('pointerleave', e => \{ if \(!barUnder\(e\.relatedTarget\)\) edgeAt = null; \}\);/);
  assert.match(viewerSource, /for \(const el of \[tab, bar\]\) \{\n  el\.addEventListener\('pointermove', e => \{ if \(pointsAsMouse\(e, false\) && !captured\(\)\) edgeFollow\(e\); \}\);/);
});

test('the Special Keys bar below the desktop keeps the bottom edge going until a press there, on the web desktop page and in the viewer, as the app', () => {
  // Over the key bar: on, once the mouse has been over the desktop.
  assert.match(screen, /function keysEdgeMove\(e\) \{ if \(edgeArmed\) barEdgeMove\(e\); \}/);
  assert.match(screen, /onpointermove=\{keysEdgeMove\} onpointerleave=\{barEdgeLeave\}>/);
  assert.match(viewerSource, /keyRow\.addEventListener\('pointermove', e => \{ if \(edgeArmed && pointsAsMouse\(e, false\) && !captured\(\)\) edgeFollow\(e\); \}\);/);
  // A press anywhere waits for the desktop again; out there (a key, a
  // sidebar) it stops now. So does leaving the window, as the app's.
  assert.match(screen, /const press = \(e\) => \{ edgeArmed = false; if \(!holder\?\.contains\(e\.target\) && !e\.target\?\.closest\?\.\('\.viewer \.bar, \.viewer \.tab'\)\) edgeAt = null; \};/);
  assert.match(screen, /const out = \(e\) => \{ if \(!e\.relatedTarget\) \{ edgeArmed = false; edgeAt = null; \} \};/);
  assert.match(screen, /addEventListener\('pointerdown', press, true\);\n\s+document\.addEventListener\('pointerout', out\);/);
  assert.match(viewerSource, /addEventListener\('pointerdown', e => \{ edgeArmed = false; if \(e\.target !== video && !e\.target\?\.closest\?\.\('#bar, #tab'\)\) edgeAt = null; \}, true\);/);
  assert.match(viewerSource, /document\.addEventListener\('pointerout', e => \{ if \(!e\.relatedTarget\) \{ edgeArmed = false; edgeAt = null; \} \}\);/);
  assert.match(screen, /edgeArmed = true;\n\s+edgeFollow\(e\);/);
  assert.match(viewerSource, /edgeArmed = true;\n\s+edgeFollow\(e\);/);
});

test("a pen points but isn't the mouse, on the web desktop page and in the viewer: it neither hides the trackpad cursor nor pushes an edge", () => {
  assert.match(screen, /if \(pointsAsMouse\(e, false\)\) \{\n\s+mouseNow = true;/);
  assert.match(viewerSource, /if \(asMouse && pointerShown && !captured\(\) && !viewOnly\) \{ pointerShown = false;/);
  assert.match(viewerSource, /if \(asMouse\) \{\n\s+edgeArmed = true;/);
});
