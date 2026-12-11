// What a chat shows, worked out once: the unread count, the line under the
// last own message (Sending, Sent, Seen), the typing dots, links, the name
// and time over a message. The browser viewer carries a copy (its
// <chat-logic> block) and the app lib/features/session/chat/chat_logic.dart;
// all three are held to design/chat-cases.json by their tests.

/// The count on Chat: up to 9, then 9+ ('' for none).
export function badgeText(unread) {
  return unread <= 0 ? '' : unread > 9 ? '9+' : String(unread);
}

/// What's said under the last own message: 'sending', 'sent', 'seen' or
/// null. [messages] in order ({id, mine, acked}); [seen] the newest id the
/// other side showed (it and everything before it). Without [live] (an
/// agent from before chat_live), only Sending, as before.
export function deliveryState(messages, seen, live) {
  let last = -1;
  for (let i = messages.length - 1; i >= 0; i--) if (messages[i].mine) { last = i; break; }
  if (last < 0) return null;
  if (!live) return messages[last].acked ? null : 'sending';
  if (seen != null) {
    const at = messages.findIndex((m) => m.id === seen);
    if (at >= last) return 'seen';
  }
  return messages[last].acked ? 'sent' : 'sending';
}

/// How long the dots stay after the other side's last "typing".
export const TYPING_SHOWN_MS = 6000;
/// How often "typing" is said again while typing goes on.
export const TYPING_EVERY_MS = 3000;

/// Until when the other side's dots show (ms), after [event] ('on', 'off'
/// or 'message': theirs arrived) at [now].
export function typingAfter(until, event, now) {
  return event === 'on' ? now + TYPING_SHOWN_MS : 0;
}

export function typingShown(until, now) {
  return now < until;
}

/// What to tell the other side as the box changes to [text] at [now]: true
/// (typing), false (stopped) or null (nothing), and the state to keep
/// ({on, at}).
export function typingToSend(state, text, now) {
  if (text.trim()) {
    if (!state.on || now - state.at >= TYPING_EVERY_MS) return { send: true, state: { on: true, at: now } };
    return { send: null, state };
  }
  if (state.on) return { send: false, state: { on: false, at: 0 } };
  return { send: null, state };
}

const ENDINGS = 'com|org|net|io|dev|app|edu|gov|co|uk|de|fr|ca|au|me|info|biz|tv|us|eu|nl|xyz|ai|ly|ch|se|no|fi|be|at|it|es|jp|nz|in|br';
const LINK = new RegExp(
  `(?:https?:\\/\\/|www\\.)[^\\s<>"]+|(?<![@\\w.:/-])(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\\.)+(?:${ENDINGS})(?::\\d+)?(?:\\/[^\\s<>"]*)?(?![\\w@-])`,
  'gi',
);

/// [text] cut into plain parts ['t', text] and links ['a', text as written,
/// address to open]: http and https only, so nothing else ever opens.
export function linkParts(text) {
  const parts = [];
  let from = 0;
  for (const m of text.matchAll(LINK)) {
    let link = m[0];
    // Trailing punctuation is the sentence's, and a ) the link didn't open.
    for (;;) {
      const end = link.at(-1);
      if ('.,!?;:\'"'.includes(end)) link = link.slice(0, -1);
      else if (end === ')' && (link.match(/\(/g) ?? []).length < (link.match(/\)/g) ?? []).length) link = link.slice(0, -1);
      else break;
    }
    if (!link) continue;
    if (m.index > from) parts.push(['t', text.slice(from, m.index)]);
    parts.push(['a', link, /^https?:\/\//i.test(link) ? link : `https://${link}`]);
    from = m.index + link.length;
  }
  if (from < text.length) parts.push(['t', text.slice(from)]);
  return parts;
}

/// The line over a message: "Jodie, 4:41 PM".
export function metaLine(name, time) {
  return `${name}, ${time}`;
}

/// Whether a message gets its name and time: a new sender, or 5 minutes on.
/// Messages {mine, from, at (seconds)}.
export function showMeta(previous, message) {
  if (!previous) return true;
  return previous.mine !== message.mine || previous.from !== message.from || message.at - previous.at >= 300;
}

/// The id to say Seen for (the newest of theirs), or null when it was said.
export function seenToSend(messages, lastSent) {
  for (let i = messages.length - 1; i >= 0; i--) {
    if (!messages[i].mine) return messages[i].id === lastSent ? null : messages[i].id;
  }
  return null;
}

/// What a message from the other side brings: the chime unless the chat is
/// open with its window (tab) in front, never without sound; the system's
/// notification whenever it isn't in front, so never while the chat's open
/// in front.
export function chatAlert({ open, front, sound }) {
  return { chime: sound && !(open && front), notify: !front };
}

/// The system's notification for a message while the page is out of sight
/// (the tab behind, or another window in front), as the app's: once the
/// browser allows it, asked on the first message sent ([ask], a click),
/// never by itself. Silent (the chime is the sound); a browser's has no
/// reply box, so clicking it brings the page back ([onClick]).
export function chatNotifier(onClick) {
  let shown = null;
  const can = () => typeof window !== 'undefined' && window.isSecureContext && 'Notification' in window;
  return {
    ask() {
      if (can() && Notification.permission === 'default') Notification.requestPermission().catch(() => {});
    },
    show(title, body) {
      if (!can() || Notification.permission !== 'granted') return;
      try {
        const n = new Notification(title, { body, tag: 'periscope-chat', renotify: true, silent: true });
        n.onclick = () => { window.focus(); n.close(); onClick?.(); };
        shown = n;
      } catch { /* a phone's browser shows them only from a service worker */ }
    },
    close() { shown?.close(); shown = null; },
  };
}

let audio = null;
/// A soft two-note chime for a message (E5, then A5), quiet, as the app's
/// and the viewer's. Browsers allow it once the page has been used.
export function chime() {
  try {
    audio ??= new AudioContext();
    const t0 = audio.currentTime;
    for (const [start, len, hz] of [[0, 0.18, 659.25], [0.11, 0.3, 880]]) {
      const o = audio.createOscillator();
      const g = audio.createGain();
      o.frequency.value = hz;
      g.gain.setValueAtTime(0, t0 + start);
      g.gain.linearRampToValueAtTime(0.14, t0 + start + 0.012);
      g.gain.exponentialRampToValueAtTime(0.0001, t0 + start + len);
      o.connect(g).connect(audio.destination);
      o.start(t0 + start);
      o.stop(t0 + start + len + 0.02);
    }
  } catch { /* no sound here */ }
}
