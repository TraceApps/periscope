// Signed-In Devices (Account): how one sign-in reads, as the server knows it
// ({client, system, app, address, created, used}). The app's words, rule
// for rule (lib/features/server/manage/signed_in.dart), with the same test.
import { t } from './i18n.js';
import { ago } from './time.js';

/** "Firefox on Linux", "Periscope on Android", either alone when only one
 *  is known, "Unknown device" for a sign-in from before these were kept. */
export function deviceName(s) {
  const client = s?.client || '';
  const system = s?.system || '';
  if (client && system) return t('accountDeviceOn', { client, system });
  return client || system || t('accountDeviceUnknown');
}

/** The lines under it: when it was last used and from where, then when it
 *  was made. What isn't known is left out. */
export function deviceLines(s, now = Date.now()) {
  const lines = [];
  if (s.used) {
    const when = ago(s.used, false, now);
    lines.push(s.address ? t('accountDeviceUsedFrom', { when, address: s.address }) : t('accountDeviceUsed', { when }));
  }
  if (s.created) lines.push(t('accountDeviceMade', { when: ago(s.created, false, now) }));
  return lines;
}

/** A browser, or the app on a phone or a computer. */
export function deviceIcon(s) {
  if (!s.app) return 'browser';
  return s.system === 'Android' || s.system === 'iOS' ? 'device-mobile' : 'laptop';
}

/** How many sign-ins Signed-In Devices shows before Show All. */
export const SIGN_INS_SHOWN = 5;

/** Signed-In Devices in the order it shows them: this device first, then
 *  the most recently used; the first SIGN_INS_SHOWN of them unless all.
 *  The app's shownSignIns, rule for rule. */
export function shownSignIns(list, all = false) {
  const last = (s) => s.used ?? s.created ?? 0;
  const sorted = [...(list ?? [])].sort((a, b) => (b.current ? 1 : 0) - (a.current ? 1 : 0) || last(b) - last(a));
  return all ? sorted : sorted.slice(0, SIGN_INS_SHOWN);
}
