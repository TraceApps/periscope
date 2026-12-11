// What a chat shows on every side: the web console's chat.js (Share My
// Screen) and the browser viewer's copy of it, against the cases the app's
// test reads too (design/chat-cases.json, test/chat_logic_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as web from '../src/lib/chat.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/chat-cases.json', import.meta.url), 'utf8'));
const viewerSource = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
const block = viewerSource.slice(viewerSource.indexOf('// <chat-logic>'), viewerSource.indexOf('// </chat-logic>'));
const viewer = new Function(`${block}\nreturn { badgeText, deliveryState, typingAfter, typingShown, typingToSend, linkParts, metaLine, showMeta, seenToSend, chatAlert };`)();
const sides = [['the web console', web], ['the viewer', viewer]];

for (const [side, chat] of sides) {
  test(`${side}: the unread count goes up to 9, then 9+`, () => {
    for (const [n, want] of cases.badge) assert.equal(chat.badgeText(n), want, String(n));
  });
  test(`${side}: Sending, Sent or Seen under the last own message`, () => {
    for (const [messages, seen, live, want] of cases.delivery) {
      const list = messages.map(([id, mine, acked]) => ({ id, mine, acked }));
      assert.equal(chat.deliveryState(list, seen, live), want, JSON.stringify([messages, seen, live]));
    }
  });
  test(`${side}: the typing dots go 6 s after the last, on stopped and on a message`, () => {
    for (const [events, now, want] of cases.typingShown) {
      let until = 0;
      for (const [at, e] of events) until = chat.typingAfter(until, e, at);
      assert.equal(chat.typingShown(until, now), want, JSON.stringify([events, now]));
    }
  });
  test(`${side}: typing is said at most every 3 s, stopped once`, () => {
    for (const [steps, want] of cases.typingSend) {
      let state = { on: false, at: 0 };
      const got = steps.map(([at, text]) => {
        const r = chat.typingToSend(state, text, at);
        state = r.state;
        return r.send;
      });
      assert.deepEqual(got, want, JSON.stringify(steps));
    }
  });
  test(`${side}: links are found, http and https only`, () => {
    for (const [text, want] of cases.links) assert.deepEqual(chat.linkParts(text), want, text);
  });
  test(`${side}: a name and time, without middle dots`, () => {
    for (const [name, time, want] of cases.meta) assert.equal(chat.metaLine(name, time), want);
    for (const [prev, m, want] of cases.showMeta) {
      const as = (x) => x && { mine: x[0], from: x[1], at: x[2] };
      assert.equal(chat.showMeta(as(prev), as(m)), want, JSON.stringify([prev, m]));
    }
  });
  test(`${side}: Seen is said once for the newest of theirs`, () => {
    for (const [messages, last, want] of cases.seenToSend) {
      assert.equal(chat.seenToSend(messages.map(([id, mine]) => ({ id, mine })), last), want, JSON.stringify([messages, last]));
    }
  });
  test(`${side}: a chime unless chat's open in front, a notification whenever it isn't in front`, () => {
    for (const [open, front, sound, chime, notify] of cases.alert) {
      assert.deepEqual(chat.chatAlert({ open, front, sound }), { chime, notify }, JSON.stringify([open, front, sound]));
    }
  });
}
