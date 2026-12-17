// Remote Printing in the browser viewer (its <print-logic> block), against
// the cases the app's test reads too (design/print-cases.json,
// test/print_logic_test.dart). The web console's own sessions (RDP and VNC)
// have no printer of Periscope's: an agent's session is the viewer.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/print-cases.json', import.meta.url), 'utf8'));
const arb = JSON.parse(readFileSync(new URL('../../../../../lib/l10n/app_en.arb', import.meta.url), 'utf8'));
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewerSource.slice(viewerSource.indexOf('// <print-logic>'), viewerSource.indexOf('// </print-logic>'));
const bytes = viewerSource.slice(viewerSource.indexOf('function formatBytes('), viewerSource.indexOf('\n}\n', viewerSource.indexOf('function formatBytes(')) + 2);
const viewer = new Function(`${bytes}\n${block}\nreturn { printMenu, printWhyText, printedDetail, printoutName, printIn, PRINTOUTS_MOST, PRINTOUTS_BYTES };`)();

test("More's Remote Printing row", () => {
  for (const [input, want] of cases.menu) assert.deepEqual(viewer.printMenu(input), want, JSON.stringify(input));
});

test("a printout's line", () => {
  for (const [input, want] of cases.detail) assert.equal(viewer.printedDetail(input), want, JSON.stringify(input));
});

test("each why in the app's words", () => {
  const host = 'Desk';
  const fill = key => arb[key].replace('{host}', host);
  assert.equal(viewer.printWhyText('update', host), fill('printWhyUpdate'));
  assert.equal(viewer.printWhyText('off', host), fill('printWhyOff'));
  assert.equal(viewer.printWhyText('setup', host), fill('printWhySetup'));
  assert.equal(viewer.printWhyText('cups', host), fill('printWhyCups'));
  assert.equal(viewer.printWhyText('service', host), fill('printWhyService'));
  assert.equal(viewer.printWhyText('other', host), fill('printWhyOther'));
  assert.equal(viewer.printWhyText('anything', host), fill('printWhyOther'));
});

test('the viewer offers Remote Printing in More, and its card, by the app\'s words', () => {
  assert.match(viewerSource, /label: 'Remote Printing', icon: 'printer'/);
  for (const key of ['sessionRemotePrinting', 'printedPrint', 'printedSave']) assert.ok(viewerSource.includes(arb[key]), key);
  for (const key of ['sessionRemotePrintingOn', 'sessionRemotePrintingOff']) assert.ok(viewerSource.includes(arb[key].replace('{host}', '${COMPUTER}')), key);
  assert.ok(viewerSource.includes(arb.printedTitle.replace('{host}', '${COMPUTER}').replace('{name}', '${p.name}')), 'printedTitle');
  // Said to the computer as the files channel opens, and as it's turned
  // on or off; a printout's parts gathered and handed on whole.
  assert.match(viewerSource, /if \(printOn\) link\.dc\.send\(JSON\.stringify\(\{ op: 'printing', on: true, acks: true \}\)\)/);
  assert.match(viewerSource, /if \(m\.op === 'printed'\) \{ printsComing\.head\(m, this\); return; \}/);
  // Each acknowledged on the channel it came on; a cut one let go.
  assert.match(viewerSource, /if \(ack && this\.dc\.readyState === 'open'\) this\.dc\.send\(JSON\.stringify\(ack\)\)/);
  assert.match(viewerSource, /printsComing\.cut\(this\)/);
  // Too many held: the app's words.
  assert.ok(viewerSource.includes(arb.printedTooMany.replace('{name}', '${p.name}')), 'printedTooMany');
});

test("a printout's name is always a PDF's, whatever the computer said", () => {
  for (const [said, want] of cases.names) assert.equal(viewer.printoutName(said), want, JSON.stringify(said));
  assert.equal(viewer.printoutName(`${'x'.repeat(300)}.exe`), `${'x'.repeat(120)}.pdf`);
  assert.equal(viewer.printoutName(undefined), 'Printout.pdf');
});

// A printout as the computer sends it to printIn: its head, its parts,
// its end; what came of it.
function send(into, { id, name = 'Report.pdf', key, bytes, size = bytes.length, cut = false }) {
  into.head({ op: 'printed', id, name, pages: 2, size, ...(key ? { key } : {}) });
  for (let at = 0; at < bytes.length; at += 7) into.chunk(id, new TextEncoder().encode(bytes.slice(at, at + 7)));
  if (cut) { into.cut(); }
  return into.done(id);
}

test('printouts come whole, a PDF from the first byte, each acknowledged and shown once', () => {
  const into = viewer.printIn();
  const pdf = '%PDF-1.7 a printout';
  // From an agent with keys: acknowledged, and shown.
  let got = send(into, { id: 0x80000001, key: 'k1', bytes: pdf, name: 'Invoice\u202efdp.exe' });
  assert.deepEqual(got.ack, { op: 'printed', id: 0x80000001, ok: true });
  assert.equal(got.printout.name, 'Invoicefdp.pdf');
  assert.equal(got.printout.pages, 2);
  assert.equal(got.printout.size, pdf.length);
  // Sent again (its acknowledgment lost): acknowledged, not shown twice.
  got = send(into, { id: 0x80000002, key: 'k1', bytes: pdf });
  assert.deepEqual(got.ack, { op: 'printed', id: 0x80000002, ok: true });
  assert.equal(got.printout, null);
  // Not a PDF from its first byte: refused, and said.
  got = send(into, { id: 0x80000003, key: 'k2', bytes: ' %PDF-1.7' });
  assert.deepEqual(got, { ack: { op: 'printed', id: 0x80000003, ok: false }, printout: null });
  got = send(into, { id: 0x80000004, key: 'k3', bytes: 'MZ' });
  assert.equal(got.ack.ok, false);
  // Short of its size, past it, or cut by a dropped connection: nothing
  // acknowledged (it comes again), nothing shown.
  assert.deepEqual(send(into, { id: 0x80000005, key: 'k4', bytes: pdf, size: pdf.length + 1 }), { ack: null, printout: null });
  assert.deepEqual(send(into, { id: 0x80000006, key: 'k5', bytes: pdf, size: 4 }), { ack: null, printout: null });
  assert.deepEqual(send(into, { id: 0x80000007, key: 'k6', bytes: pdf, cut: true }), { ack: null, printout: null });
  assert.ok(send(into, { id: 0x80000008, key: 'k6', bytes: pdf }).printout, 'whole the next time');
  // From an agent from before acknowledgments: shown, nothing said.
  got = send(into, { id: 0x80000009, bytes: pdf });
  assert.equal(got.ack, null);
  assert.ok(got.printout);
  // Too big to be one: not taken at all.
  into.head({ op: 'printed', id: 0x8000000a, name: 'Big.pdf', size: (100 << 20) + 1 });
  assert.equal(into.has(0x8000000a), false);
});

test('one printout comes at a time', () => {
  const into = viewer.printIn();
  into.head({ op: 'printed', id: 1, name: 'A.pdf', size: 8, key: 'a' });
  into.chunk(1, new TextEncoder().encode('%PDF'));
  // Another starting lets the first go.
  into.head({ op: 'printed', id: 2, name: 'B.pdf', size: 8, key: 'b' });
  into.chunk(1, new TextEncoder().encode('-1.7'));
  assert.deepEqual(into.done(1), { ack: null, printout: null });
  into.chunk(2, new TextEncoder().encode('%PDF-1.7'));
  assert.equal(into.done(2).printout.name, 'B.pdf');
  // An older connection ending doesn't cut one coming on the new one.
  const older = {}, newer = {};
  into.head({ op: 'printed', id: 3, name: 'C.pdf', size: 8, key: 'c' }, newer);
  into.cut(older);
  assert.equal(into.has(3), true);
  into.cut(newer);
  assert.equal(into.has(3), false);
});

test('the shown printouts have the app\'s limits', () => {
  const app = readFileSync(new URL('../../../../../lib/features/session/printouts.dart', import.meta.url), 'utf8');
  assert.match(app, new RegExp(`const int printoutsMost = ${viewer.PRINTOUTS_MOST};`));
  assert.equal(viewer.PRINTOUTS_BYTES, 256 << 20);
  assert.match(app, /const int printoutsBytes = 256 << 20;/);
});
