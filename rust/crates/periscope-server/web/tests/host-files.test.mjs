// A saved host's files: an SSH or SFTP host's over its own port, said with
// it, a desktop's over SSH on port 22 ("· SSH"), as the app's (files_host.dart
// filesHostFor, Protocol.overSsh) and the server's (gateway.rs). The command
// bar draws each host with its kind's icon (KIND_ICONS, the app's kindIcon).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { overSsh, KIND_ICONS } from '../src/lib/kinds.js';

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), 'utf8');

test('SSH and SFTP hosts go over their own port', () => {
  assert.equal(overSsh({ protocol: 'ssh' }), true);
  assert.equal(overSsh({ protocol: 'sftp' }), true);
  assert.equal(overSsh({ protocol: 'rdp' }), false);
  assert.equal(overSsh({ protocol: 'vnc' }), false);
  assert.equal(overSsh(null), false);
});

test("the files page names the host's own port, and SSH only for a desktop", () => {
  const s = src('pages/HostFiles.svelte');
  assert.match(s, /describeNetworkError\(m\.error, host\?\.address \?\? '', overSsh\(host\) \? host\.port : 22\)/);
  assert.match(s, /\{overSsh\(host\) && host\.port !== 22 \? `:\$\{host\.port\}` : ''\}\{overSsh\(host\) \? '' : ' · SSH'\}/);
  assert.doesNotMatch(s, /host\.protocol === 'ssh' \? host\.port : 22/);
});

test("the command bar gives each saved host its kind's icon", () => {
  const s = src('lib/CommandBar.svelte');
  assert.match(s, /icon: KIND_ICONS\[h\.protocol\] \?\? 'desktop-tower',/);
  assert.equal(KIND_ICONS.sftp, 'folders');
});
