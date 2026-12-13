// Draw's painting: the web console's draw-paint.js (Share My Screen) and
// the browser viewer's copy of it paint a board the same way, as the spec
// has it; and the viewer's Draw is where it belongs (its bar, for guests too).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as rules from '../src/lib/draw.js';
import { paintBoard } from '../src/lib/draw-paint.js';

const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const between = (a, b) => {
  const i = viewerSource.indexOf(a);
  return i < 0 ? '' : viewerSource.slice(i, viewerSource.indexOf(b, i));
};
const logic = between('// <draw-logic>', '// </draw-logic>');
const paint = between('// <draw-paint>', '// </draw-paint>');
const viewer = logic && paint ? new Function(`${logic}\n${paint}\nreturn { newBoard, applyDraw, paintBoard };`)() : null;

// A canvas context that writes down what's done with it.
function recorder() {
  const log = [];
  const g = { log };
  for (const k of ['save', 'restore', 'beginPath', 'moveTo', 'lineTo', 'arc', 'rect', 'stroke', 'fill']) {
    g[k] = (...a) => log.push([k, ...a.map((n) => (typeof n === 'number' ? Math.round(n * 1000) / 1000 : n))]);
  }
  for (const k of ['strokeStyle', 'fillStyle', 'lineWidth', 'lineCap', 'lineJoin', 'globalAlpha']) {
    Object.defineProperty(g, k, { set: (v) => log.push([k, typeof v === 'number' ? Math.round(v * 1000) / 1000 : v]) });
  }
  return g;
}

const RECT = { left: 100, top: 50, w: 1000, h: 500 };
function sample(d) {
  const b = d.newBoard();
  d.applyDraw(b, { s: 1, t: 'pen', c: '#e2b451', w: 40, p: [1000, 1000, 2000, 1500, 3000, 1000], e: 1 }, 'me', 0);
  d.applyDraw(b, { s: 2, t: 'highlighter', c: '#5fb4ff', w: 180, p: [1000, 5000, 5000, 5000] }, 'me', 100);
  d.applyDraw(b, { s: 3, t: 'arrow', c: '#f06a7e', w: 40, p: [0, 0, 5000, 5000] }, 'o:v1', 200);
  d.applyDraw(b, { s: 4, t: 'box', c: '#3dd9a4', w: 2, p: [6000, 6000, 8000, 9000], e: 1 }, 'o:v1', 300);
  d.applyDraw(b, { s: 5, t: 'laser', c: '#c58bff', w: 60, p: [5000, 5000], e: 0 }, 'o:v2', 0);
  d.applyDraw(b, { s: 5, t: 'laser', c: '#c58bff', w: 60, p: [5200, 5000] }, 'o:v2', 350);
  d.applyDraw(b, { s: 5, t: 'laser', c: '#c58bff', w: 60, p: [5400, 5000] }, 'o:v2', 700);
  d.applyDraw(b, { s: 6, t: 'pen', c: '#ff9a52', w: 40, p: [9000, 9000] }, 'me', 700);
  return b;
}

test('the viewer carries its copy of the painting', () => assert.ok(viewer, 'viewer.html has no <draw-paint> block'));

test('the viewer paints a board exactly as the web console does', () => {
  const a = recorder(), b = recorder();
  paintBoard(a, sample(rules), 700, RECT);
  viewer.paintBoard(b, sample(viewer), 700, RECT);
  assert.deepEqual(b.log, a.log);
});

test('a highlighter is one path at its own alpha; widths are of the height, at least 1.5 px', () => {
  const g = recorder();
  paintBoard(g, sample(rules), 700, RECT);
  const log = g.log.map((e) => JSON.stringify(e));
  // Highlighter: its color, alpha 0.35, then one moveTo and one lineTo.
  const at = log.indexOf(JSON.stringify(['strokeStyle', '#5fb4ff']));
  assert.ok(at >= 0);
  const mine = g.log.slice(at, g.log.findIndex((e, i) => i > at && e[0] === 'restore'));
  assert.deepEqual(mine.find((e) => e[0] === 'globalAlpha'), ['globalAlpha', 0.35]);
  assert.equal(mine.filter((e) => e[0] === 'moveTo').length, 1);
  assert.deepEqual(mine.find((e) => e[0] === 'lineWidth'), ['lineWidth', 9]);
  // The box (width 2 of 10000 of 500 px = 0.1 px) is drawn 1.5 px wide.
  assert.ok(log.includes(JSON.stringify(['lineWidth', 1.5])));
  assert.ok(log.includes(JSON.stringify(['rect', 700, 350, 200, 150])));
});

test("a laser's trail fades back from its head, which has a halo", () => {
  const g = recorder();
  const b = rules.newBoard();
  rules.applyDraw(b, { s: 1, t: 'laser', c: '#c58bff', w: 60, p: [5000, 5000] }, 'x', 0);
  rules.applyDraw(b, { s: 1, t: 'laser', c: '#c58bff', w: 60, p: [6000, 5000] }, 'x', 350);
  paintBoard(g, b, 350, RECT);
  const alphas = g.log.filter((e) => e[0] === 'globalAlpha').map((e) => e[1]);
  // The segment (its newer point, just drawn: 1), the halo (0.3), the head (1).
  assert.deepEqual(alphas, [1, 0.3, 1]);
  const arcs = g.log.filter((e) => e[0] === 'arc').map((e) => e[3]);
  assert.deepEqual(arcs, [4.8, 2.7]);
});

test("the viewer's Draw button is in its bar before Chat, and not hidden for a share link's guest", () => {
  const draw = viewerSource.indexOf('<button id="drawBtn"');
  const chat = viewerSource.indexOf('<button id="chatBtn"');
  assert.ok(draw > 0 && draw < chat);
  const guestRule = viewerSource.split('\n').find((l) => l.includes('body.guest #touchBtn'));
  assert.ok(guestRule && !guestRule.includes('drawBtn'));
  // Words as the app's ARB has them.
  for (const w of ['Stop Drawing', "Drawing. Your clicks don't reach the computer.", "Drawing. Your taps don't reach the computer.", 'Esc to stop',
    'Pick a Color', 'Your Color', 'Drawings stay until you turn Keep off.']) assert.ok(viewerSource.includes(w), w);
  const arb = JSON.parse(readFileSync(new URL('../../../../../lib/l10n/app_en.arb', import.meta.url), 'utf8'));
  for (const k of ['sessionDraw', 'sessionDrawStop', 'drawHint', 'drawHintTouch', 'drawHintEsc', 'drawLaser', 'drawPen', 'drawHighlighter', 'drawArrow', 'drawBox',
    'drawColor', 'drawColorPick', 'drawUndo', 'drawClear', 'drawKeep', 'drawKeepHint']) assert.ok(viewerSource.includes(arb[k]), `${k}: ${arb[k]}`);
});

// dev18 parity round (fixes18c): the viewer's Draw as the app's.
const appDraw = readFileSync(new URL('../../../../../lib/features/session/session_draw.dart', import.meta.url), 'utf8');
const appBar = readFileSync(new URL('../../../../../lib/features/session/widgets/draw_bar.dart', import.meta.url), 'utf8');
const appSession = readFileSync(new URL('../../../../../lib/features/session/remote_session_screen.dart', import.meta.url), 'utf8');

test('a phone: Stop Drawing takes the bar\'s one free button while drawing, Chat goes to More', () => {
  assert.match(viewerSource, /@media \(max-width: 519\.98px\) \{\n\s+#bar #drawBtn:not\(\.on\), body\.drawing #bar #viewOnlyBtn, body\.drawing #bar #chatBtn \{ display: none; \}/);
  assert.match(viewerSource, /shown\(chat\) && \(!viewOnlyBtn\.hidden \|\| document\.body\.classList\.contains\('drawing'\) \|\| !\(chat\.dataset\.unread/);
  // View Only on the bar takes the slot; watching (Together) or a view-only
  // right leaves it to unread Chat, as the app's (viewOnlyBtn null there).
  assert.match(viewerSource, /#bar #chatBtn:not\(\[data-unread\]\):not\(\[data-open\]\), #bar\.viewslot #chatBtn \{ display: none; \}/);
  assert.match(viewerSource, /bar\.classList\.toggle\('viewslot', !viewOnlyBtn\.hidden\);/);
  assert.ok(appSession.includes('final viewOnlyBtn = _viewOnly && !_controlLimited && !_watching'));
  // The app's: Stop Drawing first in the one slot, Chat in More when it isn't there.
  assert.ok(appSession.includes('? (_draw.on ? drawBtn : null) ??\n              viewOnlyBtn ??'));
  assert.ok(appSession.includes('if (chatBtn != null && contextual != chatBtn)'));
});

test('Keep turned on is said on both, not only in its tip', () => {
  assert.match(viewerSource, /if \(keep\) notice\('Drawings stay until you turn Keep off\.'\);/);
  assert.match(appDraw, /onKeepOn: \(\) => _s\._notices\n\s+\.\.hideCurrentSnackBar\(\)\n\s+\.\.showSnackBar\(SnackBar\(content: Text\(context\.l10n\.drawKeepHint\)\)\),/);
});

test('Esc closes the color picker first, then leaves; D and Esc with any modifier are not Draw\'s', () => {
  assert.match(viewerSource, /if \(!offered \|\| e\.ctrlKey \|\| e\.altKey \|\| e\.metaKey \|\| e\.shiftKey \|\| cardUp\(\)\) return;/);
  assert.match(viewerSource, /if \(!pop\.hidden\) \{ closePop\(\); swatchBtn\.focus\(\{ preventScroll: true \}\); \} else setOn\(false\);/);
  assert.match(appDraw, /case DrawKey\.closePicker:\n\s+_draw\.setPicking\(false\);/);
});

test('one size and color for the bar\'s icons, as each side\'s session bar; touch-sized colors', () => {
  assert.match(viewerSource, /#drawBar \.icon \{ width: 34px; height: 34px; border-radius: 8px; color: var\(--text\); \}/);
  assert.match(viewerSource, /#drawBar \.icon svg \{ width: 20px; height: 20px; \}/);
  assert.match(viewerSource, /#bar \.icon svg \{ width: 20px; height: 20px; \}/);
  assert.match(viewerSource, /#drawBar \.icon svg \{ width: 22px; height: 22px; \}/);
  assert.match(appBar, /static double iconSize\(bool touch\) => touch \? 22 : 20;/);
  assert.match(appBar, /IconThemeData\(size: DrawBar\.iconSize\(touch\), color: selected \? c\.accent : c\.textPrimary\)/);
  assert.match(viewerSource, /@media \(pointer: coarse\) \{ #drawColors button \{ width: var\(--min-tap\); height: var\(--min-tap\); \} #drawColors button i \{ width: 26px; height: 26px; \} \}/);
  assert.match(appBar, /static double swatchFor\(\{required bool touch\}\) => touch \? Tk\.minTap : 34;/);
  assert.match(appBar, /size: touch \? 26 : 22,/);
});

test('the same motion: a quarter of its height over --quick, in and out, the hint faded under a notice', () => {
  assert.match(viewerSource, /@starting-style \{ #drawBar \{ opacity: 0; translate: 0 25%; \} #drawHint \{ opacity: 0; translate: 0 -25%; \} \}/);
  assert.match(viewerSource, /#drawBar\[hidden\] \{ opacity: 0; translate: 0 25%; transition-timing-function: var\(--exit\); \}/);
  assert.match(viewerSource, /#drawHint\[hidden\] \{ opacity: 0; translate: 0 -25%; transition-timing-function: var\(--exit\); \}/);
  const bar = viewerSource.slice(viewerSource.indexOf('  #drawBar { position'), viewerSource.indexOf('@starting-style { #drawBar'));
  assert.match(bar, /transition: opacity var\(--quick\) var\(--ease\), translate var\(--quick\) var\(--ease\), display var\(--quick\) allow-discrete;/);
  assert.doesNotMatch(bar, /180ms/);
  assert.match(viewerSource, /#drawHint\.under \{ opacity: 0;/);
  assert.match(viewerSource, /@media \(prefers-reduced-motion: reduce\) \{ #drawBar, #drawHint \{ transition: none; \} \}/);
  assert.match(appDraw, /begin: Offset\(0, fromBelow \? 0\.25 : -0\.25\)/);
  assert.match(appDraw, /final motion = MediaQuery\.disableAnimationsOf\(context\) \? Duration\.zero : Tk\.quick;/);
  assert.match(appDraw, /valueListenable: _s\._notices\.current,\n\s+builder: \(context, notice, hint\) => AnimatedOpacity\(/);
});

test('the hint\'s words follow the pointer pressed on the picture, on both', () => {
  assert.match(viewerSource, /if \(e\.pointerType === 'touch' \|\| e\.pointerType === 'mouse'\) hintWords\(e\.pointerType === 'touch'\);/);
  assert.match(viewerSource, /hintWords\(touchScreen\);/);
  assert.match(appDraw, /if \(e is PointerDownEvent\) _drawPointerKind\(e\.kind\);/);
  assert.match(appDraw, /DrawHint\(key: const ValueKey<String>\('draw-hint'\), touch: _drawTouchWords\)/);
});
