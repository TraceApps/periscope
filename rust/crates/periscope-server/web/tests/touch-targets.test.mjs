import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

// A finger's worth (44 px) on a touch screen for the small controls the
// visual pass measured under 40 on a phone (2026-12), each through a
// coarse-pointer rule that comes after the rule it overrides.
const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), 'utf8');

const cases = [
  ['lib/Segmented.svelte', '.small button { min-height: 32px', '@media (pointer: coarse) { button, .fill button, .small button { min-height: var(--min-tap); } }'],
  ['lib/AppearanceCard.svelte', '.swatch { display: inline-flex', '@media (pointer: coarse) { .swatch { width: var(--min-tap); height: var(--min-tap);'],
  ['pages/Computers.svelte', '.fold { display: flex', '@media (pointer: coarse) { .fold { min-height: var(--min-tap); } }'],
  ['pages/DeviceDetail.svelte', '.tag-add input { height: 30px', '@media (pointer: coarse) { .tag-add input { height: var(--min-tap); } }'],
  ['lib/SshSignIn.svelte', '.seg button { padding', '@media (pointer: coarse) { .seg button { min-height: var(--min-tap); } }'],
  ['lib/ComputerCard.svelte', '.wake { margin-left: auto', '@media (pointer: coarse) { .wake { min-height: var(--min-tap); min-width: var(--min-tap);'],
  ['lib/Select.svelte', '.trigger.as-inline { height: 36px', '@media (pointer: coarse) { .trigger.as-inline { height: var(--min-tap); } }'],
  ['lib/FileBrowser.svelte', '.crumbs { display: flex', '.crumbs .crumb { min-height: var(--min-tap); min-width: var(--min-tap);'],
];

for (const [file, base, coarse] of cases) {
  test(`${file}: a touch screen's size, after the base rule`, () => {
    const s = src(file);
    const at = s.indexOf(base);
    assert.ok(at >= 0, `no "${base}"`);
    const big = s.indexOf(coarse);
    assert.ok(big >= 0, `no coarse rule "${coarse}"`);
    // In the crumbs' case the coarse block may come first: it sits in its
    // own media block, a different selector from the base.
    if (!file.endsWith('FileBrowser.svelte')) assert.ok(big > at, 'the coarse rule comes before the rule it overrides, so it loses');
  });
}

test("a computer's select box has a label to tap round it", () => {
  assert.match(src('lib/ComputerCard.svelte'), /<label class="pickhit"><input class="pick" type="checkbox"/);
  assert.match(src('lib/ComputerCard.svelte'), /@media \(pointer: coarse\) \{ \.pickhit::after \{ content: ''; position: absolute; inset: -13px; \} \}/);
});

test('the ways back are tall enough to tap', () => {
  for (const f of ['pages/HostFiles.svelte', 'pages/ComputerFiles.svelte', 'pages/Screen.svelte', 'pages/DeviceDetail.svelte', 'lib/PageHead.svelte']) {
    assert.match(src(f), /class="(link|back) tall-hit"/, f);
  }
  // Terminal's and a person's way back is the page header's, above its title.
  assert.match(src('pages/Terminal.svelte'), /<PageHead [^>]*back=/);
  assert.match(src('pages/Person.svelte'), /<PageHead [^>]*back=/);
  assert.match(src('app.css'), /\.tall-hit::after \{ content: ''; position: absolute; inset: -11px -4px; \}/);
});
