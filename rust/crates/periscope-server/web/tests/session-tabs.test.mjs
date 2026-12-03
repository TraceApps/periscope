// Connect on a computer someone else is using asks first; one this browser
// is showing already is brought forward, as the app's Connect asks too.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { connectChoice, sayTakeOver, sessionWindow } from '../src/lib/session-tabs.js';

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), 'utf8');

/** How deep in {#if}/{#each}/{#snippet} blocks [needle] sits in a page's markup. */
function depth(page, needle) {
  const markup = page.slice(page.lastIndexOf('</script>'));
  const at = markup.indexOf(needle);
  assert.ok(at > 0, `${needle} isn't there`);
  let d = 0;
  for (const m of markup.slice(0, at).matchAll(/\{(#|\/)(if|each|snippet|key|await)\b/g)) d += m[1] === '#' ? 1 : -1;
  return d;
}

test('Connect asks before taking a computer over from someone else', () => {
  const desk = { id: 4, name: 'Desk', online: true, viewer: 'Alex (Chrome on Linux)' };
  assert.equal(connectChoice(desk, false), 'ask');
  // This browser's own tab is the one connected: brought forward, no question.
  assert.equal(connectChoice(desk, true), 'open');
  assert.equal(connectChoice({ ...desk, viewer: null }, false), 'open');
  assert.equal(connectChoice({ ...desk, online: false }, false), 'open');
});

test('each computer has one tab', () => {
  assert.equal(sessionWindow(4), 'periscope-session-4');
  assert.notEqual(sessionWindow(4), sessionWindow(5));
});

// The question is shown whatever else is open: inside another dialog's
// {#if} (Add Computer's), Connect on an In Use card showed nothing at all.
test('In Use is asked from the page itself, not from inside another dialog', () => {
  for (const page of ['pages/Computers.svelte', 'pages/DeviceDetail.svelte']) {
    assert.equal(depth(src(page), '{#if inUse}'), 0, page);
  }
});

// Connect Anyway is said in this browser's storage, never in the address,
// so a link can't take a computer over for the person who opens it.
test('Connect Anyway is said in storage, not in the address', () => {
  const kept = new Map();
  sayTakeOver(4, { setItem: (k, v) => kept.set(k, v) });
  assert.ok(Date.now() - Number(kept.get('periscope-take-4')) < 1000);
  for (const page of ['pages/Computers.svelte', 'pages/DeviceDetail.svelte']) assert.doesNotMatch(src(page), /take=1/, page);
  const viewer = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
  assert.doesNotMatch(viewer, /searchParams\.get\('take'\)/);
  assert.match(viewer, /periscope-take-\$\{CONFIG\.device\}/);
});
