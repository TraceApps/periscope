// The app's words for these, by the same keys (lib/core/format.dart's
// timeAgo, manage_common.dart's untilText).
import { t } from './i18n.js';

// Calendar days from [from] to [to] (Dates), counted on local dates so a
// day of 23 or 25 hours (daylight saving) is still one day, as the app's
// calendarDays.
function calendarDays(from, to) {
  const day = (d) => Date.UTC(d.getFullYear(), d.getMonth(), d.getDate());
  return Math.round((day(to) - day(from)) / 86400000);
}

/** "Now", "Just now", "5 min ago", "Yesterday", "3 days ago", then the date,
 *  from seconds since 1970: the app's timeAgo, rule for rule. */
export function ago(at, online, now = Date.now()) {
  if (online) return t('computerNow');
  const s = Math.floor(now / 1000) - at;
  if (s < 45) return t('timeJustNow');
  // 45 to 59 seconds is a minute, never "0 min ago".
  if (s < 3600) return t('timeMinutesAgo', { count: Math.max(1, Math.floor(s / 60)) });
  if (s < 86400) return t('timeHoursAgo', { count: Math.floor(s / 3600) });
  const when = new Date(at * 1000);
  const today = new Date(now);
  const d = calendarDays(when, today);
  if (d === 1) return t('timeYesterday');
  if (d < 7) return t('timeDaysAgo', { count: d });
  return when.toLocaleDateString([], when.getFullYear() === today.getFullYear()
    ? { month: 'short', day: 'numeric' } : { year: 'numeric', month: 'short', day: 'numeric' });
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

/** "until 7:44 PM", "until tomorrow at 7:44 PM", "until Friday at 7:44 PM",
 *  then "until Oct 20 at 7:44 PM" a week or more out: the app's untilText. */
export function until(at, now = Date.now()) {
  const when = new Date(at * 1000);
  const time = when.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  const days = calendarDays(new Date(now), when);
  if (days <= 0) return t('timeUntil', { time });
  if (days === 1) return t('timeUntilTomorrow', { time });
  const day = days < 7 ? when.toLocaleDateString([], { weekday: 'long' }) : when.toLocaleDateString([], { month: 'short', day: 'numeric' });
  return t('timeUntilDay', { day, time });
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
