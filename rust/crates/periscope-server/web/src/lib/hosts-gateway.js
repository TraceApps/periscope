// Whether this server opens saved hosts (the web terminal is on), as
// Computers and the Add chooser need to know: when to ask again after a
// failed ask, and what Add Host says meanwhile.

import { t } from './i18n.js';

/** How long to wait before asking again after [error] on the [again]th try
 *  (sooner, then less often), or null not to: signed out or not allowed,
 *  where asking again only fails again (signing in takes over). */
export function gatewayRetryIn(error, again) {
  if (error?.status === 401 || error?.status === 403) return null;
  return Math.min(30000, 2000 * 2 ** again);
}

/** What Add Host says under its name: what it adds when saved hosts are on
 *  ([gateway] true), that it's being checked (null, no [error] yet), why it
 *  can't be told ([error]), or that they're off (false; [admin] is told
 *  where to turn them on). */
export function addHostWords(gateway, error, admin) {
  if (gateway === true) return t('hostsAddHostBody');
  if (gateway === null) return error || t('statusChecking');
  return admin ? t('computersHostsOffAdmin') : t('computersHostsOff');
}
