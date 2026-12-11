// node --test: the browser being helped speaks as a help device does.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { HelpDevice, aboutFor, browserOf, chatLine, controlFrom, drawLine, fingerprintOf, level, linesOf, osOf, pairingCode, preferH264, qualityLine, relayAddrs, ufragOf } from '../src/lib/help-device.js';

const WIN_CHROME = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Safari/537.36';
const MAC_SAFARI = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_6) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15';
const CROS = 'Mozilla/5.0 (X11; CrOS x86_64 14541.0.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Safari/537.36';
const EDGE = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Safari/537.36 Edg/129.0.0.0';
const FIREFOX_LINUX = 'Mozilla/5.0 (X11; Linux x86_64; rv:131.0) Gecko/20100101 Firefox/131.0';

// The same vector as periscope-stream's identity.rs test: both ends show
// the same six digits.
test('the pairing code is the one the viewers work out', async () => {
  assert.equal(await pairingCode('AA:BB', 'CC:DD', 'x|y'), '560 749');
});

test('the system and the browser, from the browser itself', () => {
  assert.deepEqual(osOf(WIN_CHROME), { id: 'windows', name: 'Windows' });
  assert.deepEqual(osOf(MAC_SAFARI), { id: 'macos', name: 'macOS' });
  assert.deepEqual(osOf(CROS), { id: 'chromeos', name: 'ChromeOS' });
  assert.deepEqual(osOf(FIREFOX_LINUX), { id: 'linux', name: 'Linux' });
  assert.equal(browserOf(WIN_CHROME), 'Chrome');
  assert.equal(browserOf(EDGE), 'Edge');
  assert.equal(browserOf(MAC_SAFARI), 'Safari');
  assert.equal(browserOf(FIREFOX_LINUX), 'Firefox');
});

// Control as well as watching: Periscope Help on Windows, the command on
// Linux, which Periscope Agent runs on. Never on a Chromebook (its UA says
// X11 and Linux-like things, but the agent doesn't run on ChromeOS): it
// shares its screen in the browser, as a Mac does.
test('control is offered only where the agent runs', async () => {
  const ANDROID = 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Mobile Safari/537.36';
  assert.equal(controlFrom(WIN_CHROME), 'windows');
  assert.equal(controlFrom(EDGE), 'windows');
  assert.equal(controlFrom(FIREFOX_LINUX), 'linux');
  assert.equal(controlFrom(CROS), null);
  assert.equal(controlFrom(MAC_SAFARI), null);
  assert.equal(controlFrom(ANDROID), null);
  // The help page asks it, and nothing else, which it is.
  const { readFileSync } = await import('node:fs');
  const page = readFileSync(new URL('../src/pages/Help.svelte', import.meta.url), 'utf8');
  assert.match(page, /const control = controlFrom\(ua\);/);
  assert.doesNotMatch(page, /CrOS|\/Linux\|X11/);
});

test('it says it can only be watched, and shows where you point', () => {
  const a = aboutFor(WIN_CHROME);
  assert.equal(a.host, 'Chrome on Windows');
  assert.deepEqual(a.limits, ['control', 'files', 'clipboard']);
  assert.equal(a.points, true);
  assert.equal(a.chat, true);
  assert.equal(a.files, false);
  assert.equal(a.moves, false);
});

test('fingerprints, ufrags and the relay are read from the SDP', () => {
  const sdp = 'v=0\r\na=ice-ufrag:abcd\r\na=fingerprint:sha-256 ab:cd:ef\r\na=candidate:psrelay0 1 udp 2 203.0.113.1 28740 typ host\r\na=candidate:psrelay1 1 udp 1 192.0.2.4 28740 typ host\r\na=candidate:1 1 udp 1 198.51.100.9 5000 typ srflx\r\n';
  assert.equal(fingerprintOf(sdp), 'AB:CD:EF');
  assert.equal(ufragOf(sdp), 'abcd');
  assert.deepEqual([...relayAddrs(sdp)], ['203.0.113.1 28740', '192.0.2.4 28740']);
  assert.equal(fingerprintOf(''), '');
});

// As host.rs grades it.
test('the connection is graded as a device grades it', () => {
  assert.equal(level(20, 0), 'good');
  assert.equal(level(null, 0), 'good');
  assert.equal(level(151, 0), 'fair');
  assert.equal(level(20, 11), 'fair');
  assert.equal(level(20, 51), 'poor');
  assert.deepEqual(JSON.parse(qualityLine({ rtt: 30, loss: 2, kbps: 900, fps: 30, path: 'relay' }).slice(2)),
    { level: 'good', rtt: 30, loss: 2, kbps: 900, full_kbps: 900, fps: 30, full_fps: 30, side: null, path: 'relay' });
});

test('H.264 goes first, constrained baseline in packetization mode 1 first of all', () => {
  const codecs = [
    { mimeType: 'video/VP8' },
    { mimeType: 'video/H264', sdpFmtpLine: 'level-asymmetry-allowed=1;packetization-mode=0;profile-level-id=42e01f' },
    { mimeType: 'video/H264', sdpFmtpLine: 'level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=640c1f' },
    { mimeType: 'video/H264', sdpFmtpLine: 'level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=42e01f' },
    { mimeType: 'video/rtx' },
  ];
  assert.deepEqual(preferH264(codecs).map((c) => `${c.mimeType} ${c.sdpFmtpLine ?? ''}`.trim()), [
    'video/H264 level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=42e01f',
    'video/H264 level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=640c1f',
    'video/H264 level-asymmetry-allowed=1;packetization-mode=0;profile-level-id=42e01f',
    'video/VP8',
    'video/rtx',
  ]);
});

test('several lines in one message are each read', () => {
  assert.deepEqual(linesOf('z 1920 1080\nr 30\n'), ['z 1920 1080', 'r 30']);
});

test('chat: Sent, Seen and typing are read, and said to be taken', () => {
  assert.equal(aboutFor(WIN_CHROME).chat_live, true);
  assert.deepEqual(chatLine('c {"ack":"b1"}'), { ack: 'b1' });
  assert.deepEqual(chatLine('c {"seen":"v2"}'), { seen: 'v2' });
  assert.deepEqual(chatLine('c {"typing":true}'), { typing: true });
  assert.deepEqual(chatLine('c {"id":"v3","text":"hi"}'), { id: 'v3', text: 'hi' });
  assert.equal(chatLine('c {"reaction":"x"}'), null);
  assert.equal(chatLine('c nonsense'), null);
});

test('chat: what is written with nobody watching waits, then goes in order', () => {
  globalThis.Worker ??= class { postMessage() {} };
  const track = { addEventListener() {}, getSettings: () => ({}) };
  const heard = { sent: [], chats: [], acks: [], seen: [], typing: [] };
  const d = new HelpDevice('t', { getVideoTracks: () => [track] }, {
    state() {}, chat: (c) => heard.chats.push(c), chatAck: (id) => heard.acks.push(id), chatSeen: (id) => heard.seen.push(id),
    typing: (on) => heard.typing.push(on), sent: (ids) => heard.sent.push(...ids),
  });
  const lines = [];
  const v = { in: false, by: 'Jo', channel: { readyState: 'open', send: (l) => lines.push(l) } };
  d.viewer = v;
  assert.equal(d.say('   '), null);
  const a = d.say('first');
  const b = d.say('second');
  assert.equal(a.waiting, true);
  assert.deepEqual(lines, []);
  // Someone's in: both go, in order, and the page is told.
  v.in = true;
  d.sendWaiting();
  assert.deepEqual(lines.map((l) => JSON.parse(l.slice(2)).text), ['first', 'second']);
  assert.deepEqual(heard.sent, [a.id, b.id]);
  // Now straight away; their ack, seen and typing reach the page.
  assert.equal(d.say('third').waiting, false);
  d.line(v, `c ${JSON.stringify({ ack: a.id })}`);
  d.line(v, `c ${JSON.stringify({ seen: b.id })}`);
  d.line(v, 'c {"typing":true}');
  d.line(v, 'c {"id":"v1","text":"hello"}');
  d.line(v, 'c {"id":"v1","text":"hello"}');
  assert.deepEqual(heard.acks, [a.id]);
  assert.deepEqual(heard.seen, [b.id]);
  assert.deepEqual(heard.typing, [true]);
  assert.equal(heard.chats.length, 1);
  assert.equal(heard.chats[0].from, 'Jo');
  // Each of theirs acknowledged, the second time too (a resend).
  assert.equal(lines.filter((l) => l === 'c {"ack":"v1"}').length, 2);
  d.seen('v1');
  d.typing(false);
  assert.deepEqual(lines.slice(-2), ['c {"seen":"v1"}', 'c {"typing":false}']);
  d.ticker = { postMessage() {}, terminate() {} };
});

test('draw: the helper draws on this page, not in the picture; their lines reach the page once they are in', () => {
  const a = aboutFor(WIN_CHROME);
  assert.equal(a.draws, true);
  assert.equal(a.draws_in_picture, false);
  assert.deepEqual(drawLine('D {"s":1,"t":"pen","c":"#e2b451","w":40,"p":[1,2],"e":1}'), { s: 1, t: 'pen', c: '#e2b451', w: 40, p: [1, 2], e: 1 });
  assert.deepEqual(drawLine('D {"undo":3}'), { undo: 3 });
  assert.equal(drawLine('D [1,2]'), null);
  assert.equal(drawLine('D nonsense'), null);
  globalThis.Worker ??= class { postMessage() {} };
  const track = { addEventListener() {}, getSettings: () => ({}) };
  const drawn = [], gone = [];
  const d = new HelpDevice('t', { getVideoTracks: () => [track] }, { state() {}, draw: (m, by) => drawn.push([by, m]), drawGone: (by) => gone.push(by) });
  const v = { in: false, by: 'Jo', pc: { close() {} }, offer: '', channel: { readyState: 'open', send() {} } };
  d.viewer = v;
  d.line(v, 'D {"clear":1}');
  assert.deepEqual(drawn, []);
  v.in = true;
  d.line(v, 'D {"s":2,"t":"laser","c":"#5fb4ff","w":60,"p":[5000,5000]}');
  d.line(v, 'D {"keep":true}');
  assert.deepEqual(drawn, [['Jo', { s: 2, t: 'laser', c: '#5fb4ff', w: 60, p: [5000, 5000] }], ['Jo', { keep: true }]]);
  d.gone(v, true);
  assert.deepEqual(gone, ['Jo']);
  d.ticker = { postMessage() {}, terminate() {} };
});
