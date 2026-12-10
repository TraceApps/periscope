// A saved host's card menu offers what the server lets its viewer do
// (gateway.rs usable_host: the owner, or anyone it's shared with): Connect,
// its files and Power for everyone, Wake only for its owner (the MAC is
// theirs), the rest only for its owner. The app's menu is the same
// (test/shared_hosts_test.dart).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const page = readFileSync(new URL('../src/pages/Computers.svelte', import.meta.url), 'utf8');
const start = page.indexOf('const h = it.host;');
const shared = page.slice(start, page.indexOf('if (!h.mine) return items;', start));

test("a host shared with you has its files and Power, never Wake", () => {
  assert.ok(start > 0 && shared.length > 0);
  assert.match(shared, /^\s*if \(h\.protocol !== 'sftp'\) items\.push\(\{ label: t\('navFiles'\)/m, 'Files for every saved host but SFTP (it opens its files)');
  assert.match(shared, /^\s*items\.push\(\{ label: t\('powerMenu'\)/m, 'Power for every saved host');
  assert.match(shared, /if \(h\.mine && h\.options\?\.mac[^\n]*t\('commonWake'\)/, 'Wake for the owner only');
  assert.match(shared, /if \(h\.mine && !h\.options\?\.mac\) items\.push\(\{ label: t\('hostSetUpWake'\)/, 'Set Up Wake for the owner, with no MAC yet');
});

test("the command bar finds any saved host's files, as its menu", () => {
  const bar = readFileSync(new URL('../src/lib/CommandBar.svelte', import.meta.url), 'utf8');
  assert.match(bar, /canFiles: true, hasPage: false/);
});
