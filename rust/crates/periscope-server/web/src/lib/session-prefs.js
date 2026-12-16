// A remote session's own choices in this browser, as the app's Settings has
// them for its device: Confirm Before Disconnecting, Follow Remote Cursor
// and Follow Remote Window Focus, and a touch screen's Pointer Speed,
// Magnifier and Natural Scrolling. Kept under the same keys
// the agent's browser viewer reads (viewer.html), so one choice in Settings
// > Remote Desktop holds for both; the defaults are the app's.

export const KEYS = {
  confirmDisconnect: 'periscope-confirm-disconnect',
  pointerSpeed: 'periscope-pointer-speed',
  magnifier: 'periscope-magnifier',
  naturalScroll: 'periscope-natural-scroll',
  shareClipboard: 'periscope-share-clipboard',
  followCursor: 'periscope-follow-cursor',
  followFocus: 'periscope-follow-focus',
};

function read(key) {
  try { return localStorage.getItem(key); } catch { return null; }
}
export function keep(key, value) {
  try { localStorage.setItem(key, String(value)); } catch {}
}

// Off unless asked for, as the app's.
export const confirmDisconnect = (v = read(KEYS.confirmDisconnect)) => v === '1';
// 0.5 to 2 times, 1 when unset or unreadable, as the app's slider.
export function pointerSpeed(v = read(KEYS.pointerSpeed)) {
  const n = Number.parseFloat(v ?? '');
  return Number.isFinite(n) ? Math.min(2, Math.max(0.5, n)) : 1;
}
// On unless turned off, as the app's.
export const magnifier = (v = read(KEYS.magnifier)) => v !== '0';
export const naturalScroll = (v = read(KEYS.naturalScroll)) => v !== '0';
// Share Clipboard, on unless turned off, as the app's: off, nothing is read
// from or written to this device's clipboard by a session itself (More's
// own items still do, when pressed).
export const shareClipboard = (v = read(KEYS.shareClipboard)) => v !== '0';
// Follow Remote Cursor and Follow Remote Window Focus, off unless asked
// for, as the app's: the viewer shows the monitor the computer's pointer, or
// its window in use, goes to (the Monitors menu turns them on and off too).
export const followCursor = (v = read(KEYS.followCursor)) => v === '1';
export const followFocus = (v = read(KEYS.followFocus)) => v === '1';
