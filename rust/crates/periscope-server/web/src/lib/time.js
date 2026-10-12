// The app's words for these, by the same keys (lib/core/format.dart's
// timeAgo, manage_common.dart's untilText).
import { t } from './i18n.js';

/** "Now", "5 min ago", "2 h ago", "3 days ago", from seconds since 1970. */
export function ago(at, online) {
  if (online) return t('computerNow');
  const s = Math.max(0, Math.floor(Date.now() / 1000) - at);
  if (s < 60) return t('timeJustNow');
  if (s < 3600) return t('timeMinutesAgo', { count: Math.floor(s / 60) });
  if (s < 86400) return t('timeHoursAgo', { count: Math.floor(s / 3600) });
  const d = Math.floor(s / 86400);
  return d === 1 ? t('timeYesterday') : t('timeDaysAgo', { count: d });
}

/** A day's heading in a log, from seconds since 1970: words.today,
 *  words.yesterday, or "Friday, October 9" (by calendar day, here). */
export function dayHeading(at, words, now = Date.now()) {
  const date = new Date(at * 1000);
  const today = new Date(now);
  const yesterday = new Date(now);
  yesterday.setDate(yesterday.getDate() - 1);
  const same = (a, b) => a.toDateString() === b.toDateString();
  if (same(date, today)) return words.today;
  if (same(date, yesterday)) return words.yesterday;
  return date.toLocaleDateString([], { weekday: 'long', month: 'long', day: 'numeric' });
}

/** "until 7:44 PM", "until tomorrow at 7:44 PM", "until Friday at 7:44 PM". */
export function until(at) {
  const when = new Date(at * 1000);
  const time = when.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  const days = Math.round((new Date(when).setHours(0, 0, 0, 0) - new Date().setHours(0, 0, 0, 0)) / 86400000);
  if (days <= 0) return t('timeUntil', { time });
  if (days === 1) return t('timeUntilTomorrow', { time });
  return t('timeUntilDay', { day: when.toLocaleDateString([], { weekday: 'long' }), time });
}

/** "8:22 PM", from seconds since 1970. */
export function clock(at) {
  return new Date(at * 1000).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
}

/** "8:14 PM to 8:22 PM" for a run of the same thing, or just "8:22 PM"
 *  when it all happened within the same minute. */
export function span(from, to) {
  const a = clock(from), b = clock(to);
  return a === b ? b : t('timeSpan', { from: a, to: b });
}
