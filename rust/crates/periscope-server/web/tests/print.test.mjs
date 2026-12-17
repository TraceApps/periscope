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
const viewer = new Function(`${bytes}\n${block}\nreturn { printMenu, printWhyText, printedDetail };`)();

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
  assert.match(viewerSource, /if \(printOn\) link\.dc\.send\(JSON\.stringify\(\{ op: 'printing', on: true \}\)\)/);
  assert.match(viewerSource, /if \(m\.op === 'printed'\)/);
});
