// A remote session's own choices in this browser, as the app's Settings has
// them for its device: Confirm Before Disconnecting, and a touch screen's
// Pointer Speed, Magnifier and Natural Scrolling. Kept under the same keys
// the agent's browser viewer reads (viewer.html), so one choice in Settings
// > Remote Desktop holds for both; the defaults are the app's.

export const KEYS = {
  confirmDisconnect: 'periscope-confirm-disconnect',
  pointerSpeed: 'periscope-pointer-speed',
  magnifier: 'periscope-magnifier',
  naturalScroll: 'periscope-natural-scroll',
  shareClipboard: 'periscope-share-clipboard',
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
