// Privacy Mode on every side: the web console's privacy.js and the browser
// viewer's copy of it, against the cases the app's test reads too
// (design/privacy-cases.json, test/privacy_logic_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as web from '../src/lib/privacy.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/privacy-cases.json', import.meta.url), 'utf8'));
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewerSource.slice(viewerSource.indexOf('// <privacy-logic>'), viewerSource.indexOf('// </privacy-logic>'));
const viewer = new Function(`${block}\nreturn { privacyMenu, privacyWhyKey, privacyNoticeKey, privacyParse };`)();
const arb = JSON.parse(readFileSync(new URL('../../../../../lib/l10n/app_en.arb', import.meta.url), 'utf8'));

for (const [side, p] of [['the web console', web], ['the viewer', viewer]]) {
  test(`${side}: More's Privacy Mode row`, () => {
    for (const [input, want] of cases.menu) assert.deepEqual(p.privacyMenu(input), want, JSON.stringify(input));
  });
  test(`${side}: why not, in the app's words`, () => {
    for (const [why, key] of cases.why) {
      assert.equal(p.privacyWhyKey(why), key, why);
      assert.ok(arb[key], key);
    }
  });
  test(`${side}: what's said as the agent answers`, () => {
    for (const [state, why, was, key] of cases.notice) assert.equal(p.privacyNoticeKey(state, why, was), key, JSON.stringify([state, why, was]));
  });
  test(`${side}: the agent's K lines`, () => {
    assert.deepEqual(p.privacyParse('K 1'), { state: 'on', why: null });
    assert.deepEqual(p.privacyParse('K 0'), { state: 'off', why: null });
    assert.deepEqual(p.privacyParse('K t'), { state: 'taken', why: null });
    assert.deepEqual(p.privacyParse('K s 1'), { state: 'showing', why: null });
    assert.deepEqual(p.privacyParse('K s 0'), { state: 'covered', why: null });
    assert.deepEqual(p.privacyParse('K x service Privacy Mode needs Periscope Agent installed.'), { state: 'refused', why: 'service' });
    assert.deepEqual(p.privacyParse('K x'), { state: 'refused', why: 'other' });
    assert.equal(p.privacyParse('k 1'), null);
  });
}

test("the viewer's words are the app's, with the computer's name for {host}", () => {
  const table = viewerSource.slice(viewerSource.indexOf('const PRIVACY_WORDS = {'), viewerSource.indexOf('const privacyWords'));
  const keys = [...new Set(cases.why.map(w => w[1]).concat(['privacyOn', 'privacyOff', 'privacyEndedThere', 'privacyShowing']))];
  for (const key of keys) {
    const m = table.match(new RegExp(`${key}: \\(\\) => (['"\`])(.*?)\\1,\\n`));
    assert.ok(m, key);
    assert.equal(m[2].replaceAll('${COMPUTER}', '{host}'), arb[key], key);
  }
  assert.match(viewerSource, /label: 'Privacy Mode', icon: 'detective'/);
  assert.equal(arb.sessionPrivacyMode, 'Privacy Mode');
  assert.match(viewerSource, /chip\.innerHTML = svg\('detective'\) \+ '<span>Private<\/span>';/);
  assert.equal(arb.privacyChip, 'Private');
  assert.ok(viewerSource.includes("chip.title = `" + arb.privacyChipTip.replace('{host}', '${COMPUTER}') + '`;'));
  assert.ok(viewerSource.includes("textContent = 'Turn On Privacy Mode?'") && arb.privacyConfirmTitle === 'Turn On Privacy Mode?');
  const body = arb.privacyConfirmBody.replaceAll('{host}', '${COMPUTER}').replace('{name}', "${draw.state.name || 'You'}");
  assert.ok(viewerSource.includes('textContent = `' + body + '`;'), 'the confirm says what the app says');
  assert.ok(viewerSource.includes("go.textContent = 'Turn On';") && arb.privacyConfirmOk === 'Turn On');
});

test('the viewer sends K 1 and K 0, hears every K line, asks once per browser, and forgets it on a drop', () => {
  assert.match(viewerSource, /send\(`K \$\{on \? 1 : 0\}`\);/);
  assert.match(viewerSource, /else if \(line\.startsWith\('K '\)\) privacySaid\(line\);/);
  assert.match(viewerSource, /localStorage\.getItem\(PRIVACY_ASKED\) === '1'/);
  assert.match(viewerSource, /inputBlocked = false;\n(.*\n){2}  privacyOn = false;\n  showPrivate\(false\);/);
  assert.match(viewerSource, /document\.getElementById\('privateChip'\)\.addEventListener\('click', \(\) => setPrivacy\(false\)\);/);
  // Right after Block Keyboard and Mouse in More.
  assert.match(viewerSource, /send\(`B \$\{inputBlocked \? 0 : 1\}`\) \}\] : \[\]\),\n.*\n {4}\.\.\.privacyRow\(\),/);
});
