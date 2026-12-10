import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { toolbarChord, cadChord, barStep } from '../src/lib/bar-keys.js';

// The browser viewer is one page and can't import bar-keys.js: its copy
// (between the bar-keys marks) is run through the same cases.
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewerSource.slice(viewerSource.indexOf('// <bar-keys>'), viewerSource.indexOf('// </bar-keys>'));
const viewer = new Function(`${block}\nreturn { toolbarChord, cadChord, barStep };`)();
const ours = readFileSync(new URL('../src/lib/bar-keys.js', import.meta.url), 'utf8');
const both = [['the web console', { toolbarChord, cadChord, barStep }], ['the viewer', viewer]];

test("the viewer's copy is the web console's, word for word", () => {
  const mine = ours.slice(ours.indexOf('// <bar-keys>'), ours.indexOf('// </bar-keys>'));
  assert.equal(block, mine);
});

for (const [side, k] of both) {
  test(`Ctrl+Alt+Home opens the toolbar, and nothing near it does (${side})`, () => {
    assert.equal(k.toolbarChord({ ctrlKey: true, altKey: true, key: 'Home', code: 'Home' }), true);
    // The number pad's Home (Num Lock off).
    assert.equal(k.toolbarChord({ ctrlKey: true, altKey: true, key: 'Home', code: 'Numpad7' }), true);
    assert.equal(k.toolbarChord({ ctrlKey: true, altKey: false, key: 'Home', code: 'Home' }), false);
    assert.equal(k.toolbarChord({ ctrlKey: false, altKey: true, key: 'Home', code: 'Home' }), false);
    assert.equal(k.toolbarChord({ ctrlKey: true, altKey: true, shiftKey: true, key: 'Home', code: 'Home' }), false);
    assert.equal(k.toolbarChord({ ctrlKey: true, altKey: true, metaKey: true, key: 'Home', code: 'Home' }), false);
    // Ctrl+Alt+End is Ctrl+Alt+Del's, as in the app.
    assert.equal(k.toolbarChord({ ctrlKey: true, altKey: true, key: 'End', code: 'End' }), false);
    assert.equal(k.toolbarChord({ key: 'Home', code: 'Home' }), false);
    // AltGr+Home: Windows says Ctrl and Alt are both down for AltGr.
    const altGr = { ctrlKey: true, altKey: true, key: 'Home', code: 'Home', getModifierState: (m) => m === 'AltGraph' };
    assert.equal(k.toolbarChord(altGr), false);
    assert.equal(k.toolbarChord({ ...altGr, getModifierState: () => false }), true);
  });

  test(`Ctrl+Alt+End is Ctrl+Alt+Del's, and nothing near it is (${side})`, () => {
    assert.equal(k.cadChord({ ctrlKey: true, altKey: true, key: 'End', code: 'End' }), true);
    // The number pad's End (Num Lock off).
    assert.equal(k.cadChord({ ctrlKey: true, altKey: true, key: 'End', code: 'Numpad1' }), true);
    assert.equal(k.cadChord({ ctrlKey: true, altKey: false, key: 'End', code: 'End' }), false);
    assert.equal(k.cadChord({ ctrlKey: false, altKey: true, key: 'End', code: 'End' }), false);
    assert.equal(k.cadChord({ ctrlKey: true, altKey: true, shiftKey: true, key: 'End', code: 'End' }), false);
    assert.equal(k.cadChord({ ctrlKey: true, altKey: true, metaKey: true, key: 'End', code: 'End' }), false);
    assert.equal(k.cadChord({ ctrlKey: true, altKey: true, key: 'Home', code: 'Home' }), false);
    assert.equal(k.cadChord({ key: 'End', code: 'End' }), false);
    const altGr = { ctrlKey: true, altKey: true, key: 'End', code: 'End', getModifierState: (m) => m === 'AltGraph' };
    assert.equal(k.cadChord(altGr), false);
  });

  test(`arrows go along the bar and round its ends (${side})`, () => {
    assert.equal(k.barStep('ArrowRight', 0, 4), 1);
    assert.equal(k.barStep('ArrowRight', 3, 4), 0);
    assert.equal(k.barStep('ArrowLeft', 0, 4), 3);
    assert.equal(k.barStep('ArrowLeft', 2, 4), 1);
    assert.equal(k.barStep('Home', 2, 4), 0);
    assert.equal(k.barStep('End', 0, 4), 3);
    // Nothing focused on it yet.
    assert.equal(k.barStep('ArrowRight', -1, 4), 0);
    assert.equal(k.barStep('ArrowLeft', -1, 4), 3);
    // Keys that aren't its, and an empty bar.
    assert.equal(k.barStep('Enter', 1, 4), null);
    assert.equal(k.barStep('ArrowDown', 1, 4), null);
    assert.equal(k.barStep('ArrowRight', -1, 0), null);
  });
}

// Keys pressed on the viewer's own controls stay in the page (Enter on the
// toolbar's tab, arrows and Escape in a menu, Escape on Session Info) and
// don't go to the computer.
test("the viewer keeps keys on its own controls", () => {
  const at = viewerSource.indexOf('const ours = ');
  const ours = viewerSource.slice(at, viewerSource.indexOf(';', at));
  for (const id of ['#tab', '#bar', '#monitorsMenu', '#moreMenu', '#info', '#retry', '#ended', '#leaveAsk', '#fileAsk', '#auth']) {
    assert.ok(ours.includes(id), `${id} missing from ours`);
  }
});

// Review fixes (2026-12): a mouse-clicked button doesn't hold the bar or the
// keys; keys held in the page don't stick; the bar re-folds once the
// keyboard leaves it; the cards leave the connection's own states usable.
test('the viewer lets go of the bar and its keys', () => {
  assert.match(viewerSource, /const keysOnBar = \(\) => onBar\(\) && !!document\.activeElement\.matches\?\.\(':focus-visible'\);/);
  assert.match(viewerSource, /if \(menus\(\)\.every\(m => m\.hidden\) && !keysOnBar\(\)\) closeBar\(\);/);
  assert.match(viewerSource, /bar\.addEventListener\('focusout', leftBar\);/);
  assert.match(viewerSource, /if \(down && e\.repeat && pageKeys\.has\(e\.code\)\) \{ e\.preventDefault\(\); return; \}/);
  assert.match(viewerSource, /keysDown\.clear\(\); pageKeys\.clear\(\); releaseMods\(\);/);
  assert.match(viewerSource, /const live = new Set\(\['status', 'notice', 'retry', 'ended'\]\);/);
  assert.match(viewerSource, /card\.setAttribute\('aria-label', `Connect to \$\{COMPUTER\}`\);/);
});

test('the web desktop page re-folds its bar when the keyboard leaves it', () => {
  const screen = readFileSync(new URL('../src/pages/Screen.svelte', import.meta.url), 'utf8');
  assert.match(screen, /node\.addEventListener\('focusout', out\);/);
});
