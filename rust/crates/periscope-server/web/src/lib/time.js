/** "Now", "5 min ago", "2 h ago", "3 days ago", from seconds since 1970. */
export function ago(t, online) {
  if (online) return 'Now';
  const s = Math.max(0, Math.floor(Date.now() / 1000) - t);
  if (s < 60) return 'Just now';
  if (s < 3600) return `${Math.floor(s / 60)} min ago`;
  if (s < 86400) return `${Math.floor(s / 3600)} h ago`;
  const d = Math.floor(s / 86400);
  return d === 1 ? 'Yesterday' : `${d} days ago`;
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
export function until(t) {
  const when = new Date(t * 1000);
  const time = when.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  const days = Math.round((new Date(when).setHours(0, 0, 0, 0) - new Date().setHours(0, 0, 0, 0)) / 86400000);
  if (days <= 0) return `until ${time}`;
  if (days === 1) return `until tomorrow at ${time}`;
  return `until ${when.toLocaleDateString([], { weekday: 'long' })} at ${time}`;
}

/** "8:22 PM", from seconds since 1970. */
export function clock(t) {
  return new Date(t * 1000).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
}

/** "8:14 PM to 8:22 PM" for a run of the same thing, or just "8:22 PM"
 *  when it all happened within the same minute. */
export function span(from, to) {
  const a = clock(from), b = clock(to);
  return a === b ? b : `${a} to ${b}`;
}
