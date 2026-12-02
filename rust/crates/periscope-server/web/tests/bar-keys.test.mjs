import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { toolbarChord, barStep } from '../src/lib/bar-keys.js';

// The browser viewer is one page and can't import bar-keys.js: its copy
// (between the bar-keys marks) is run through the same cases.
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewerSource.slice(viewerSource.indexOf('// <bar-keys>'), viewerSource.indexOf('// </bar-keys>'));
const viewer = new Function(`${block}\nreturn { toolbarChord, barStep };`)();
const ours = readFileSync(new URL('../src/lib/bar-keys.js', import.meta.url), 'utf8');
const both = [['the web console', { toolbarChord, barStep }], ['the viewer', viewer]];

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
