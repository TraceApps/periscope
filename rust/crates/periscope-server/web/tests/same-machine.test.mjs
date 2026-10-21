// node --test: which saved hosts are the same machine, the cases the app
// and the server run too (design/host-probe.json).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { sameMachine } from '../src/lib/same-machine.js';
import { powerRouteFor } from '../src/lib/power.js';

const doc = JSON.parse(readFileSync(new URL('../../../../../design/host-probe.json', import.meta.url), 'utf8'));

for (const c of doc.same_machine) {
  // The server's hosts (what the web console has) have no jump hosts.
  if (c.hosts.some((h) => h.jump)) continue;
  test(c.name, () => {
    const keys = Object.fromEntries(c.hosts.map((h) => [h.id, h.key ?? null]));
    const learner = c.hosts.find((h) => h.id === c.learner);
    const got = c.hosts.filter((h) => sameMachine(c.hosts, learner, h, (x) => keys[x.id])).map((h) => h.id).sort();
    assert.deepEqual(got, c.expect);
  });
}

test("Power never goes through another machine's SSH at the same address", () => {
  const nas = { id: 1, protocol: 'ssh', address: '192.0.2.5', port: 22, mine: true, fingerprint: 'NAS' };
  const pi = { id: 2, protocol: 'ssh', address: '192.0.2.5', port: 2222, mine: true, fingerprint: 'PI' };
  const pc = { id: 3, protocol: 'rdp', address: '192.0.2.5', port: 3389, mine: true };
  assert.equal(powerRouteFor([nas, pi, pc], pc), null);
  // One machine with SSH and RDP: its SSH.
  assert.equal(powerRouteFor([nas, pc], pc), nas);
});
