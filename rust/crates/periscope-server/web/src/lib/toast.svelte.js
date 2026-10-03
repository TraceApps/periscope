// Short notes that come and go, as the app's snackbars: "Saved.", "Wake
// sent." One at a time, the newest replacing the one before.

export const toasts = $state({ current: null });

let timer;
let next = 1;

/** Shows [message] for a few seconds; { error: true } for one that went
 *  wrong (kept a little longer, and said as an alert). */
export function toast(message, { error = false, ms, action = null } = {}) {
  clearTimeout(timer);
  // [action]: { label, run }, a button on the note, as a snackbar's action.
  toasts.current = { id: next++, message, error, action };
  timer = setTimeout(dismiss, ms ?? (error ? 6000 : 4000));
}

export function dismiss() {
  clearTimeout(timer);
  toasts.current = null;
}

/** Holds the note while the pointer or focus is on it, and lets it go after. */
export function hold(on) {
  clearTimeout(timer);
  if (!on && toasts.current) timer = setTimeout(dismiss, 2500);
}
