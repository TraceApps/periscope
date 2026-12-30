// Cancel near the end of an upload in the browser viewer: what's still
// waiting in the browser goes first, so the computer is told to stop rather
// than that the file is whole (it once landed, and replaced what it was
// asked about, with its row saying Canceled).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const page = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const source = page.slice(page.indexOf('class FileLink {'), page.indexOf("// The chat's logic:"));
const chunk = page.match(/const CHUNK = [^;]+;/)[0];
const FileLink = new Function(`${chunk}\nconst printsComing = { cut() {} };\n${source}\nreturn FileLink;`)();

// A channel whose queue goes only as [flush] lets it; requests answered.
function channel() {
  const dc = new EventTarget();
  Object.assign(dc, { readyState: 'open', bufferedAmount: 0, ops: [],
    send(m) {
      if (typeof m === 'string') {
        const r = JSON.parse(m);
        dc.ops.push(r.op);
        if (r.op !== 'cancel') setTimeout(() => dc.onmessage({ data: JSON.stringify({ id: r.id, ok: true }) }));
      } else dc.bufferedAmount += m.length;
    } });
  return dc;
}
const file = new Blob([new Uint8Array(500 * 1024)]);
const soon = (ms) => new Promise((r) => setTimeout(r, ms));

test('Cancel while the last of a file waits here stops it', async () => {
  const dc = channel();
  let stop = false;
  const going = new FileLink(dc).write('/there/a.bin', file, () => {}, () => stop);
  await soon(80);
  assert.ok(!dc.ops.includes('end'), 'the end was sent with the file still here');
  stop = true;
  await assert.rejects(going, /Canceled/);
  assert.ok(dc.ops.includes('cancel') && !dc.ops.includes('end'));
});

test('a file whose bytes have gone ends as before, with another still queueing', async () => {
  const dc = channel();
  const link = new FileLink(dc);
  const going = link.write('/there/a.bin', file, () => {}, () => false);
  await soon(80);
  // This file's bytes out, as many of another's queued behind them.
  link.queued += 500 * 1024;
  await going;
  assert.deepEqual(dc.ops, ['write', 'end']);
});
