// node --test: a computer's page shows Access (its owner, who it's shared
// with) only for a computer that's kept. A help session is no one's to keep
// or share (no share links, gone when the session ends; its card already
// says whose help session it is), so its page has none, as the app's
// (test/manage_screens_test.dart).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const page = readFileSync(new URL('../src/pages/DeviceDetail.svelte', import.meta.url), 'utf8');

test("a help session's page has no Access", () => {
  const at = page.indexOf("<h2>{t('deviceAccess')}</h2>");
  assert.ok(at > 0);
  // The section sits inside a block shown only for a kept computer.
  const before = page.slice(0, at);
  const open = before.lastIndexOf('{#if !d.temporary}');
  assert.ok(open > 0, 'Access is inside {#if !d.temporary}');
  assert.equal(before.slice(open).match(/\{\/if\}/g)?.length ?? 0, before.slice(open).match(/\{#if /g).length - 1);
  // And nothing inside it asks again.
  const section = page.slice(at, page.indexOf('</section>', at));
  assert.doesNotMatch(section, /d\.temporary/);
});
