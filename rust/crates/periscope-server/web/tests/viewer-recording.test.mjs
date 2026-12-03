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
