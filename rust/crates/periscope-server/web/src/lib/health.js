// Server > Overview: GET /api/health in words, a line per check, as the
// app's Overview says them (lib/features/server/manage/overview.dart). The
// server judges each check (ok, info or attention); this only words it and
// says where to fix it: a Server tab (#tab) or another page (/path).
import { andList, t } from './i18n.js';

/** "1.4 GB" and the like, in powers of 1024, as the app's formatBytes. */
export function bytes(n) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let value = n;
  let unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return `${value.toFixed(unit === 0 || value >= 100 ? 0 : 1)} ${units[unit]}`;
}

/** How long ago [at] (seconds since 1970) was, as the app's timeAgo says
 *  it: "just now" under 45 s, minutes, hours, "yesterday" and days by the
 *  calendar, then the date; lowercase inside a sentence. */
export function healthWhen(at, now = new Date()) {
  const when = new Date(at * 1000);
  const s = (now - when) / 1000;
  if (s < 45) return t('timeJustNow').toLowerCase();
  if (s < 3600) return t('timeMinutesAgo', { count: Math.max(1, Math.floor(s / 60)) });
  if (s < 86400) return t('timeHoursAgo', { count: Math.floor(s / 3600) });
  const day = (d) => Date.UTC(d.getFullYear(), d.getMonth(), d.getDate());
  const days = Math.round((day(now) - day(when)) / 86400000);
  if (days === 1) return t('timeYesterday').toLowerCase();
  if (days < 7) return t('timeDaysAgo', { count: days });
  const year = when.getFullYear() === now.getFullYear() ? {} : { year: 'numeric' };
  // In this browser's language, as time.js's dates are.
  return when.toLocaleDateString([], { month: 'short', day: 'numeric', ...year });
}

const LABELS = { 'x86_64': 'Linux x86_64', aarch64: 'Linux aarch64', 'windows-x64': 'Windows x64' };

function schedule(s) {
  return { daily: t('bkDaily'), weekly: t('bkWeekly'), monthly: t('bkMonthly') }[s] ?? s;
}

/** The checks in [h] (from /api/health) as lines: { key, state, title,
 *  detail, to }, in the order they're shown. */
export function healthLines(h, now = new Date()) {
  const lines = [];
  const add = (key, check, title, detail, to) => check && lines.push({ key, state: check.state, title, detail, to });

  const b = h.backups;
  add('backups', b, t('manageBackups'),
    b.error ? t('healthBackupsFailed', { error: b.error })
      : b.schedule === 'off' ? t('healthBackupsOff')
      : b.overdue ? t('healthBackupsOverdue', { schedule: schedule(b.schedule) })
      : b.last ? t('healthBackupsLast', { schedule: schedule(b.schedule), when: healthWhen(b.last, now) })
      : t('healthBackupsNone', { schedule: schedule(b.schedule) }),
    '#backups');

  const a = h.agents;
  add('agents', a, t('healthAgents'),
    a.computers === 0 ? t('healthAgentsNone')
      : a.behind > 0 ? t('healthAgentsBehind', { count: a.behind })
      : a.unchecked > 0 ? t('healthAgentsUnchecked', { count: a.unchecked })
      : t('healthAgentsCurrent'),
    '/deploy');

  const s = h.two_step;
  add('two_step', s, t('healthTwoStep'),
    !s.passwords ? t('healthTwoStepNoPasswords')
      : s.without.length ? t('healthTwoStepMissing', { count: s.without.length, names: andList(s.without) })
      : t('healthTwoStepAll'),
    '/people');

  const al = h.alerts;
  add('alerts', al, t('healthAlerts'),
    al.on ? t('healthAlertsOn', { count: al.watched })
      : al.watched > 0 ? t('healthAlertsNowhere', { count: al.watched })
      : t('healthAlertsOff'),
    '#notifications');

  add('email', h.email, t('healthEmail'), h.email.on ? t('healthEmailOn') : t('healthEmailOff'), '#notifications');

  add('address', h.address, t('healthAddress'), h.address.url ?? t('healthAddressUnset'), '#connection');

  const r = h.relay;
  add('relay', r, t('healthRelay'),
    !r.on ? t('healthRelayOff')
      : r.last ? t('healthRelayLast', { when: healthWhen(r.last, now) })
      : t('healthRelayUnused'),
    '#connection');

  add('passwords', h.passwords, t('healthPasswords'),
    h.passwords.strong ? t('healthPasswordsStrong') : t('healthPasswordsStandard'), '#sign-in');

  const m = h.builds.missing;
  add('builds', h.builds, t('healthBuilds'),
    m.length === 0 ? t('healthBuildsAll')
      : m.length === 3 ? t('healthBuildsNone')
      : t('healthBuildsMissing', { platforms: andList(m.map((p) => LABELS[p] ?? p)) }),
    '/deploy');

  if (h.disk) {
    const words = { free: bytes(h.disk.free), total: bytes(h.disk.total) };
    add('disk', h.disk, t('healthDisk'), h.disk.state === 'attention' ? t('healthDiskLow', words) : t('healthDiskFree', words), '#diagnostics');
  }

  // What needs an admin first, then the rest in their order.
  const rank = { attention: 0, ok: 1, info: 1 };
  return lines.map((l, i) => ({ l, i })).sort((x, y) => rank[x.l.state] - rank[y.l.state] || x.i - y.i).map(({ l }) => l);
}
