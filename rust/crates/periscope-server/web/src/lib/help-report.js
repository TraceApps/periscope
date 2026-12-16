// Session Reports (the server's help_report.rs): one help session's report
// in words, for its page and its exports. The server puts it together and
// decides what's in it; this only words it, the same as the app's
// help_report.dart (design/help-report-cases.json,
// test/help_report_test.dart). What the server saw comes as Activity
// entries, worded as Activity words them (events.js).
import { t, andList } from './i18n.js';
import { describe, duration } from './events.js';
import { bytes } from './health.js';
import { csvDocument } from './csv.js';
import { isoLocal, localOffset, fileNamePart } from './activity-export.js';

/** Activity entries that have a Session Report to view: a help session's
 *  start and end, where the server says there's one this reader may open
 *  (none from before reports, nor one they weren't in). */
export const hasReport = (e) => (e.kind === 'help_started' || e.kind === 'help_ended') && typeof e.device_id === 'number' && e.report === true;

/** Opens Session Reports ([id]: one report) from [from] ('/activity' or
 *  '/devices'), as the sidebar's links do (Shell.svelte takes it). */
export function openReports(id = null, from = '/devices') {
  history.pushState({ from }, '', id == null ? '/help-reports' : `/help-reports/${id}`);
  dispatchEvent(new PopStateEvent('popstate'));
}

/** A time with its date, in this browser's way: "Dec 16, 2026, 8:20 AM". */
export const reportWhen = (at) => new Date(at * 1000).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' });

/** How the session ended, in words. */
export function howEnded(r) {
  switch (r.how) {
    case 'person': return t('reportHowPerson');
    case 'helper': return t('reportHowHelper', { name: r.ended_by || t('evSomeone') });
    case 'lost': return t('reportHowLost');
    default: return t('reportHowLive');
  }
}

/** What the report says about the computer's own part (its chat, files
 *  and log), when it doesn't have it; null when it does. */
export function sourceNote(r) {
  switch (r.source) {
    case 'older': return t('reportSourceOlder');
    case 'phone': return t('reportSourcePhone');
    case 'browser': return t('reportSourceBrowser');
    case 'missing': return t('reportSourceMissing');
    case 'waiting': return t('reportSourceWaiting');
    case 'live': return t('reportSourceLive');
    default: return null;
  }
}

/** "3 messages, 1 file"; null when the computer's part isn't there. */
export function countsLine(r) {
  if (r.source !== 'agent') return null;
  const c = r.counts ?? {};
  return `${t('reportMessages', { count: c.messages ?? 0 })}, ${t('reportFiles', { count: c.files ?? 0 })}`;
}

/** The clipboard, counted (never what was on it); null when unused. */
export function clipboardLine(r) {
  const to = r.clipboard?.to ?? 0, from = r.clipboard?.from ?? 0;
  return to || from ? t('reportClipboard', { to, from }) : null;
}

/** The computer's system, as About said it: "Windows 11 Pro, x86_64". */
export function systemLine(r) {
  const s = r.system ?? {};
  return [s.os ?? r.os, s.desktop, s.arch].filter((x) => typeof x === 'string' && x).join(', ');
}

/** The summary's facts, in order: [label, value]. [when] words a time
 *  (unix seconds) with its date. */
export function facts(r, when) {
  const out = [[t('reportComputer'), r.computer]];
  const system = systemLine(r);
  if (system) out.push([t('reportSystem'), system]);
  if (r.person) out.push([t('reportPerson'), r.person]);
  out.push([t('reportHelper'), r.helper]);
  out.push([t('reportStarted'), when(r.started)]);
  if (r.ended != null) out.push([t('reportEnded'), when(r.ended)]);
  out.push([t('reportDuration'), duration(r.seconds ?? 0)]);
  out.push([t('reportHow'), howEnded(r)]);
  return out;
}

/** When someone was in it: "9:00 AM to 9:20 AM", or "9:00 AM to the end". */
export function stretch(p, time) {
  return p.left == null ? t('reportStayed', { from: time(p.joined) }) : t('reportStretch', { from: time(p.joined), to: time(p.left) });
}

/** One moment of the timeline: its icon, what happened, a line under it,
 *  whether it's a warning, and for a message who said it and what. [time]
 *  words a time of day. */
export function item(e, time) {
  switch (e.type) {
    case 'chat': {
      const who = e.here ? t('reportChatHere', { name: e.from }) : e.from;
      const message = e.picture ? t('reportPicture') : e.text;
      return { icon: 'chat-circle', who, message, here: !!e.here, text: `${who}: ${message}`, sub: '', warn: false };
    }
    case 'file': {
      const size = bytes(e.size ?? e.bytes ?? 0);
      const text = e.incoming ? t('reportFileIn', { name: e.name, size }) : t('reportFileOut', { name: e.name, size });
      const done = bytes(e.bytes ?? 0);
      const sub = { stopped: t('reportFileStopped', { done }), canceled: t('reportFileCanceled', { done }), failed: t('reportFileFailed', { done }) }[e.outcome] ?? '';
      return { icon: e.incoming ? 'upload-simple' : 'download-simple', text, sub, warn: !!sub };
    }
    case 'asked': {
      const who = e.who;
      const text = e.answer === 'allowed' ? t('reportAllowed', { who }) : e.answer === 'view_only' ? t('reportAllowedWatch', { who })
        : e.answer === 'ten_minutes' ? t('reportAllowedTen', { who }) : t('reportDenied', { who });
      const denied = !['allowed', 'view_only', 'ten_minutes'].includes(e.answer);
      return { icon: 'door-open', text, sub: t('reportAskedAt', { time: time(e.asked_at ?? e.at) }), warn: denied };
    }
    case 'draw':
      return { icon: 'scribble', text: t('reportDrew', { who: e.who }), sub: '', warn: false };
    default: {
      const said = describe(e.event ?? {});
      return { icon: said.icon, text: said.text, sub: '', warn: !!said.warn };
    }
  }
}

/** Who did it, for an export's Who column. */
function whoOf(e) {
  switch (e.type) {
    case 'chat': return e.from ?? '';
    case 'asked': case 'draw': return e.who ?? '';
    case 'file': return '';
    default: return e.event?.actor ?? e.event?.detail?.viewer ?? '';
  }
}

/** The list's line under a report: who helped. */
export function helpersLine(row) {
  const names = row.helpers?.length ? row.helpers : [row.helper];
  return t('reportHelpers', { names: andList(names) });
}

/** The report as plain text, to read or keep: the summary, the people,
 *  the timeline, then the log. Times as ISO 8601 in the viewer's zone. */
export function reportText(r, offsetOf = localOffset) {
  const at = (s) => isoLocal(s, offsetOf(s));
  const lines = [`${t('reportTitle')}: ${r.computer}`, ''];
  for (const [label, value] of facts(r, at)) lines.push(`${label}: ${value}`);
  for (const extra of [countsLine(r), clipboardLine(r), sourceNote(r), r.cut ? t('reportCut') : null]) if (extra) lines.push(extra);
  lines.push('', t('reportPeople'));
  if (!r.people?.length) lines.push(t('reportPeopleNone'));
  for (const p of r.people ?? []) lines.push(`${p.name}: ${stretch(p, at)}${p.invited ? ` (${t('reportInvited')})` : ''}`);
  lines.push('', t('reportTimeline'));
  for (const e of r.timeline ?? []) {
    const said = item(e, at);
    lines.push(`${at(e.at)}  ${said.text}${said.sub ? ` (${said.sub})` : ''}`);
  }
  lines.push('', t('reportTechnicalLog'), r.log ? r.log.replace(/\n$/, '') : t('reportLogNone'));
  return lines.join('\n') + '\n';
}

/** The timeline as a spreadsheet: time, who, what happened, details. */
export function reportCsv(r, offsetOf = localOffset) {
  const at = (s) => isoLocal(s, offsetOf(s));
  return csvDocument([
    [t('reportColTime'), t('reportColWho'), t('reportColWhat'), t('reportColDetails')],
    ...(r.timeline ?? []).map((e) => {
      const said = item(e, at);
      return [at(e.at), whoOf(e), said.text, said.sub];
    }),
  ]);
}

/** Everything the server gave, as JSON. */
export const reportJson = (r) => JSON.stringify(r, null, 2) + '\n';

/** "periscope-session-report-2026-12-16-DESK-7.txt". [day] is the
 *  session's day, "YYYY-MM-DD". */
export function reportFileName(r, day, format = 'text') {
  const name = fileNamePart(r.computer);
  const ext = format === 'csv' ? 'csv' : format === 'json' ? 'json' : format === 'log' ? 'log' : 'txt';
  return `periscope-session-report-${day}${name ? `-${name}` : ''}.${ext}`;
}
