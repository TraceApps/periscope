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

/** "until 7:44 PM", "until tomorrow at 7:44 PM", "until Friday at 7:44 PM". */
export function until(t) {
  const when = new Date(t * 1000);
  const time = when.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  const days = Math.round((new Date(when).setHours(0, 0, 0, 0) - new Date().setHours(0, 0, 0, 0)) / 86400000);
  if (days <= 0) return `until ${time}`;
  if (days === 1) return `until tomorrow at ${time}`;
  return `until ${when.toLocaleDateString([], { weekday: 'long' })} at ${time}`;
}
