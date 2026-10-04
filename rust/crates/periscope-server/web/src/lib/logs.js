// A computer's logs as its agent lists them (one for each session, one for
// the time between sessions): what each is called and the line under it.
// The app says the same (lib/features/server/manage/agent_logs.dart).

/** "Session with Sam", "Between Sessions", "Other Output", "Agent Log". */
export function logTitle(log) {
  if (log.kind === 'session') return log.viewers?.length ? `Session with ${log.viewers.join(', ')}` : 'Session';
  if (log.kind === 'agent') return 'Between Sessions';
  if (log.kind === 'output') return 'Other Output';
  // An agent from before keeps one log.
  return 'Agent Log';
}

/** "Today 7:26 AM", "Yesterday 9:10 PM", "Oct 2, 9:10 PM", for seconds since 1970. */
export function logWhen(t, now = new Date()) {
  const when = new Date(t * 1000);
  const time = when.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  const days = Math.round((new Date(now).setHours(0, 0, 0, 0) - new Date(when).setHours(0, 0, 0, 0)) / 86400000);
  if (days === 0) return `Today ${time}`;
  if (days === 1) return `Yesterday ${time}`;
  return `${when.toLocaleDateString([], { month: 'short', day: 'numeric' })}, ${time}`;
}

/** "12 min", "2 h 5 min", "Under 1 min", for a length in seconds. */
export function logLength(s) {
  if (s < 60) return 'Under 1 min';
  if (s < 3600) return `${Math.floor(s / 60)} min`;
  const m = Math.floor(s / 60) % 60;
  return m ? `${Math.floor(s / 3600)} h ${m} min` : `${Math.floor(s / 3600)} h`;
}

/** "Today 7:26 AM · 12 min · 48 KB", "... · 3 min so far · ...", "· Detailed". */
export function logDetail(log, now = new Date()) {
  const parts = [];
  if (log.started) parts.push(logWhen(log.started, now));
  if (log.started && (log.kind === 'session' || log.kind === 'agent')) {
    const end = log.ended ?? Math.floor(now.getTime() / 1000);
    parts.push(logLength(Math.max(0, end - log.started)) + (log.ended ? '' : ' so far'));
  }
  if (log.bytes != null) parts.push(`${Math.max(1, Math.round(log.bytes / 1024))} KB`);
  if (log.detailed) parts.push('Detailed');
  return parts.join(' · ');
}

/** A safe file name: "WIN-DESKTOP-2026-10-04-072604-session.log". */
export function logFileName(device, log) {
  const name = String(device).replace(/[^A-Za-z0-9-]/g, '_');
  return `${name}-${log.id === 'newest' ? 'periscope-agent' : log.id}.log`;
}
