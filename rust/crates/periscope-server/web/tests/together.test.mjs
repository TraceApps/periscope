// Together in the browser viewer (the web console's agent sessions are it),
// against the cases the app's test reads too (design/together-cases.json,
// test/together_logic_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/together-cases.json', import.meta.url), 'utf8'));
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewerSource.slice(viewerSource.indexOf('// <together-logic>'), viewerSource.indexOf('// </together-logic>'));
const v = new Function(`${block}\nreturn { togetherParse, togetherFaces, togetherBar, togetherWatchingWhy, togetherRows, togetherAsking, togetherNotice, togetherGroup, togetherNames, togetherPointerAlpha, togetherInUse };`)();
const arb = JSON.parse(readFileSync(new URL('../../../../../lib/l10n/app_en.arb', import.meta.url), 'utf8'));
const room = (k) => cases.rooms[k];

test('the faces in the bar', () => {
  for (const [k, want] of cases.faces) assert.deepEqual(v.togetherFaces(room(k)), want, k);
});
test('in control, watching or alone', () => {
  for (const [k, want] of cases.bar) assert.deepEqual(v.togetherBar(room(k)), want, k);
  for (const [k, want] of cases.why) assert.deepEqual(v.togetherWatchingWhy(room(k)), want, k);
});
test("the people sheet: who's where, and what this viewer may do", () => {
  for (const [k, want] of cases.rows) assert.deepEqual(v.togetherRows(room(k)).map((r) => ({ id: r.id, label: r.label, actions: r.actions })), want, k);
  for (const [k, want] of cases.asking) assert.deepEqual(v.togetherAsking(room(k)), want, k);
});
test("the agent's W, U and G lines", () => {
  for (const [line, want] of cases.parse) assert.deepEqual(v.togetherParse(line), want, line);
});
test("what's said, and said once when close together", () => {
  for (const [g, you, was, want] of cases.notice) {
    assert.deepEqual(v.togetherNotice(g, you, was), want, JSON.stringify(g));
    if (want) assert.ok(arb[want.key], want.key);
  }
  for (const [pending, want] of cases.group) assert.deepEqual(v.togetherGroup(pending), want, JSON.stringify(pending));
  for (const [names, want] of cases.names) assert.equal(v.togetherNames(names), want);
  assert.equal(arb.togetherNamesTwo, '{a} and {b}');
  assert.equal(arb.togetherNamesMany, '{a}, {b} and {n} more');
});
test('a named pointer fades once still', () => {
  for (const [ms, want] of cases.alpha) assert.ok(Math.abs(v.togetherPointerAlpha(0, ms) - want) < 1e-9, String(ms));
});
test('In Use: Join, and Take Over for its owner or an admin', () => {
  for (const [flags, want] of cases.inUse) assert.deepEqual(v.togetherInUse(flags), want, String(flags));
});
test("the viewer's words are the app's", () => {
  const table = viewerSource.slice(viewerSource.indexOf('const TOGETHER_WORDS = {'), viewerSource.indexOf('const togetherWords'));
  const keys = Object.keys(arb).filter((k) => k.startsWith('together') && !k.startsWith('@'));
  for (const key of keys) {
    const m = table.match(new RegExp(`\\b${key}: (['"\`])(.*?)\\1,\\n`));
    assert.ok(m, key);
    assert.equal(m[2], arb[key].replace(/\{count, plural, =1\{1 person\} other\{\{count\} people\}\}/, '{count} people'), key);
  }
  for (const key of ['sessionJoin', 'sessionTakeOver', 'sessionInUseJoin', 'sessionInUseTakeOverNote', 'sessionInUseFull', 'sessionRemoved']) {
    const m = table.match(new RegExp(`\\b${key}: (['"\`])(.*?)\\1,\\n`));
    assert.ok(m, key);
    assert.equal(m[2], arb[key], key);
  }
});
