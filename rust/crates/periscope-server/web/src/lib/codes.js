// The codes people paste or follow a link with, read the same everywhere.

/** The setup code a setup link carries after `#` (the server's log prints
 *  http://host:port/setup#CODE), upper case; '' for anything else. */
export function setupCodeFrom(hash) {
  return /^#[0-9A-Z]{5}(-[0-9A-Z]{5})+$/i.test(hash ?? '') ? hash.slice(1).toUpperCase() : '';
}

/** An authenticator's code once all six digits are in, spaces and all ("123
 *  456", as some apps show it); '' until then. */
export function sixDigits(text) {
  const digits = String(text ?? '').replace(/\s/g, '');
  return /^\d{6}$/.test(digits) ? digits : '';
}
