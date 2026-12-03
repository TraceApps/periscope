// node --test: the browser viewer's recording ends with the session, as the
// app's (remote_session_screen.dart _finishRecording on every end) and the
// web console's (Screen.svelte finish): it's saved on every way a session
// ends (all of them come to showEnded) and on Disconnect, which then waits
// for the file before leaving the page. The live proof is a headless walk.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const viewer = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const body = (name) => {
  const at = viewer.indexOf(`\nfunction ${name}(`);
  assert.ok(at >= 0, name);
  return viewer.slice(at, viewer.indexOf('\n}\n', at));
};

test('every end and Disconnect stop the recording', () => {
  assert.match(body('showEnded'), /stopRecording\(\)/);
  assert.match(body('disconnect'), /const saved = stopRecording\(\)/);
  // Leaving for Computers waits for the file (or a while), or it's lost with the page.
  assert.match(body('disconnect'), /Promise\.race\(\[saved,[^\]]*\]\)\s*\.then\(\(\) => setTimeout\(\(\) => location\.assign\('\/devices'\)/);
});

test('stopping says when the file is handed over', () => {
  assert.match(body('stopRecording'), /return r\.saved;/);
  assert.match(viewer, /r\.saved = new Promise\(done => \{ r\.savedDone = done; \}\)/);
  assert.match(viewer, /\.finally\(\(\) => \{ r\.unlock\?\.\(\); r\.savedDone\(\); \}\)/);
});

// The recording code itself, run against fakes: the page's storage (whose
// folder is made when [made] is let), a MediaRecorder, a canvas.
function recordingPage() {
  const page = { said: [], notices: [], started: 0, stopped: 0, pill: { hidden: true, innerHTML: '', querySelector: () => ({}) }, removed: [], gates: [] };
  const folder = () => ({
    getDirectoryHandle: async () => folder(),
    getFileHandle: async () => ({ createWritable: async () => ({ write: async () => {}, close: async () => {} }) }),
    removeEntry: async (id) => { page.removed.push(id); },
  });
  const root = folder();
  const env = {
    conn: { media: true },
    video: { videoWidth: 1280, videoHeight: 720 },
    navigator: { storage: { getDirectory: () => new Promise((made) => page.gates.push(() => made(root))) } },
    MediaRecorder: class {
      static isTypeSupported() { return true; }
      constructor() { this.state = 'inactive'; this.mimeType = 'video/webm'; }
      start() { this.state = 'recording'; page.started++; }
      stop() { if (this.state === 'inactive') return; this.state = 'inactive'; page.stopped++; this.onstop?.(); }
    },
    MediaStream: class {},
    HTMLCanvasElement: { prototype: { captureStream() {} } },
    AudioContext: class { constructor() { throw new Error('no sound here'); } },
    document: {
      createElement: () => ({ getContext: () => ({}), captureStream: () => ({ getVideoTracks: () => [] }) }),
      getElementById: () => page.pill,
      body: { classList: { add: () => {}, remove: () => {} } },
    },
    send: (m) => page.said.push(m),
    notice: (m) => page.notices.push(m),
    COMPUTER: 'Desk',
  };
  const code = [viewer.slice(viewer.indexOf('let rec = null;'), viewer.indexOf('const handOverBlob')),
    ...['recordSound', 'startRecording', 'endRecorder', 'stopRecording'].map((n) => {
      const at = viewer.search(new RegExp(`\\n(async )?function ${n}\\(`));
      assert.ok(at >= 0, n);
      return viewer.slice(at, viewer.indexOf('\n}\n', at) + 2);
    })].join('\n');
  const run = new Function(...Object.keys(env), `let recordStart = 0, recordTick = null;\nconst recordedFor = () => '0:00';\n${code}\nreturn { start: startRecording, stop: stopRecording, recording: () => rec };`);
  const api = run(...Object.values(env));
  return Object.assign(page, api);
}

test('a stop while the recording is starting wins: nothing recorded, nothing said, no pill', async () => {
  const realSet = globalThis.setInterval;
  const timers = [];
  globalThis.setInterval = (f, ms) => { const t = realSet(f, ms); timers.push(t); return t; };
  try {
    const page = recordingPage();
    const starting = page.start();
    // Its folder still being made: the person stops it.
    assert.ok(page.recording(), `starting (${page.notices})`);
    const saved = page.stop();
    assert.equal(page.recording(), null);
    page.gates.shift()();
    await starting;
    assert.equal(page.started, 0, 'never started');
    assert.deepEqual(page.said, [], 'the computer told nothing (no R 1, no R 0)');
    assert.equal(page.pill.hidden, true, 'no pill');
    assert.equal(page.removed.length, 1, 'its folder goes');
    assert.equal(page.recording(), null);
    await saved;

    // Unstopped, it starts and stops as before.
    const again = page.start();
    page.gates.shift()();
    await again;
    assert.equal(page.started, 1);
    assert.deepEqual(page.said, ['R 1']);
    assert.equal(page.pill.hidden, false);
    page.stop();
    assert.deepEqual(page.said, ['R 1', 'R 0']);
    assert.equal(page.stopped, 1);
    assert.equal(page.pill.hidden, true);
  } finally {
    for (const t of timers) clearInterval(t);
    globalThis.setInterval = realSet;
  }
});
