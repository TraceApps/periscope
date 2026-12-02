// Ctrl+V (Cmd+V on a Mac) pastes what's copied here, as the agent viewer's:
// V's keydown is left to the browser, whose paste brings this device's
// clipboard; that goes to the computer's clipboard, and only then does V go
// down there. Keys pressed meanwhile (V's release, Ctrl's) wait for it, in
// order. If the browser never hands the text over, V goes anyway after a
// moment (the computer pastes what it had) and [missed] says so.

/** Whether this device is a Mac (or an iPad or iPhone with a keyboard),
 *  where Cmd, not Ctrl, is the key that pastes. */
export function applePlatform(nav = typeof navigator === 'undefined' ? null : navigator) {
  return /mac|iphone|ipad|ipod/i.test(nav?.userAgentData?.platform || nav?.platform || '');
}

/** Whether a key event's modifiers are this device's paste chord: Cmd alone
 *  on a Mac, Ctrl alone elsewhere. Ctrl+V on a Mac is not: the browser
 *  pastes nothing for it, so it goes to the computer as the keys it is
 *  (with the computer's own clipboard), with no wait and no notice. */
export function pasteChord(e, apple) {
  if (e.altKey) return false;
  return apple ? !!e.metaKey && !e.ctrlKey : !!e.ctrlKey && !e.metaKey;
}

/**
 * send(key, down): a key to the computer ([key] is whatever the page passes
 * in); toClipboard(text): text to the computer's clipboard; missed(): the
 * browser gave nothing. [settle]: how long the computer's programs are
 * given to see the new clipboard before V (Windows Terminal, pasting at
 * once, gets the one before); [wait]: how long the browser's paste is
 * waited for.
 */
export function pasteKeys({ send, toClipboard, missed = () => {}, settle = 150, wait = 300 }) {
  let pasting = null;
  const pressV = () => {
    if (!pasting || pasting.sent) return;
    clearTimeout(pasting.timer);
    pasting.sent = true;
    if (!pasting.heard) missed();
    send(pasting.v, true);
    for (const [key, down] of pasting.later) send(key, down);
    if (pasting.up) pasting = null;
  };
  return {
    /** A key event. [isV]: it's the V key; [chord]: Ctrl or Cmd is held
     *  without Alt. Returns 'browser' when the event must be left to the
     *  browser (not canceled), so its paste happens; 'held' when it was
     *  taken care of here (now or later); null when the page sends it as
     *  any other key. */
    key(key, down, { isV, chord }) {
      if (isV && down && chord) {
        if (!pasting) pasting = { v: key, sent: false, heard: false, up: false, later: [], timer: setTimeout(pressV, wait) };
        return 'browser';
      }
      if (isV && !down && pasting) {
        pasting.up = true;
        if (!pasting.sent) { pasting.later.push([key, false]); return 'held'; }
        send(key, false);
        pasting = null;
        return 'held';
      }
      if (pasting && !pasting.sent) { pasting.later.push([key, down]); return 'held'; }
      return null;
    },
    /** The browser's paste, with the text it carried: whether it was this
     *  chord's (and so is taken care of). */
    pasted(text) {
      if (!pasting) return false;
      pasting.heard = true;
      clearTimeout(pasting.timer);
      if (text && !pasting.sent) {
        toClipboard(text);
        pasting.timer = setTimeout(pressV, settle);
      } else pressV();
      return true;
    },
    /** Drops a paste under way (the session ended, or the page lost focus). */
    cancel() {
      if (pasting) clearTimeout(pasting.timer);
      pasting = null;
    },
    get busy() { return !!pasting; },
  };
}
