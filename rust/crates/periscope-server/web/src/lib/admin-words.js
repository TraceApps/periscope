// How the admin pages put their facts into words, the same as the app's
// admin_words.dart (test/admin_words_test.dart expects the same):
// a person's line under their name on a phone, a computer's version and
// update state on Deploy, and the extras on an Activity row.
import { t } from './i18n.js';
import { ago } from './time.js';

/** "Just now" and "Yesterday" in lower case inside a sentence. */
function midSentence(when) {
  return when === t('timeJustNow') || when === t('timeYesterday') ? when.toLowerCase() : when;
}

/** Under a person's name on a phone: "vic, 2 computers, Last active 5 min ago". */
export function personLine(p, now = Date.now()) {
  const when = p.last_active ? midSentence(ago(p.last_active, false, now)) : t('manageNever').toLowerCase();
  return [p.username, t('hostsCount', { count: p.computers ?? 0 }), t('peopleLastActive', { when })].join(', ');
}

/** What a computer runs, on Deploy: "Linux x86_64, version 1.0.0", or only
 *  the kind while its version isn't known (never "version ?"). */
export function deployInfo(d) {
  const label = d.label || d.arch || '?';
  return d.version ? t('deployComputerInfo', { label, version: d.version }) : label;
}

const STATES = { current: 'agentCurrent', behind: 'agentBehind', unknown: 'agentUnknown', 'no-build': 'agentNoBuild' };

/** Where a computer stands on Deploy, then when an update would happen:
 *  "Out of Date, after the session", "Version unknown, offline". */
export function deployState(d) {
  const state = !d.version && d.state === 'unknown' ? t('deployVersionUnknown') : t(STATES[d.state] ?? 'agentUnknown');
  const note = !d.online ? t('deployNoteOffline') : d.state === 'behind' && d.in_use ? t('deployNoteAfterSession') : '';
  return state + note;
}

/** An Activity row's extras, in one order on every side: Undone, where it
 *  came from, then the time. */
export function activityExtras(e, when) {
  return [...(e.undone ? [t('activityUndone')] : []), ...(e.ip ? [t('activityFrom', { ip: e.ip })] : []), when];
}
