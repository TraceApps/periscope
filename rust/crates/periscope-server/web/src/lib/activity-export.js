// Export Activity: every entry that matches what Activity shows, fetched a
// big page at a time, worded by events.js exactly as the page words it,
// then written as CSV or JSON. The same as the app's activity_export.dart
// (design/activity-export-cases.json, test/activity_export_test.dart).
import { t } from './i18n.js';
import { describe, diffLines } from './events.js';
import { csvDocument } from './csv.js';

/** How many entries to a page while exporting (the server's most). */
export const EXPORT_PAGE = 1000;

/** The ranges the dialog offers, in its order, and how many days each
 *  goes back (null: everything Activity keeps). */
export const RANGES = [
  { key: 'week', days: 7 },
  { key: 'month', days: 30 },
  { key: 'all', days: null },
];
export const DEFAULT_RANGE = 'month';
export const FORMATS = ['csv', 'json'];

/** From when [range] exports, in unix seconds; null for everything. */
export function rangeSince(range, now) {
  const days = RANGES.find((r) => r.key === range)?.days ?? null;
  return days == null ? null : now - days * 86400;
}

const two = (n) => String(n).padStart(2, '0');

/** [at] (unix seconds) as ISO 8601 in the viewer's time, with its offset
 *  from UTC: "2026-12-15T09:30:00-05:00". [offset] is minutes east of UTC
 *  at that moment (so a summer entry keeps its summer offset). */
export function isoLocal(at, offset) {
  const d = new Date((at + offset * 60) * 1000);
  const sign = offset < 0 ? '-' : '+';
  const off = Math.abs(offset);
  return `${d.getUTCFullYear()}-${two(d.getUTCMonth() + 1)}-${two(d.getUTCDate())}T${two(d.getUTCHours())}:${two(d.getUTCMinutes())}:${two(d.getUTCSeconds())}`
    + `${sign}${two(Math.floor(off / 60))}:${two(off % 60)}`;
}

/** This browser's offset from UTC at [at], in minutes east. */
export const localOffset = (at) => -new Date(at * 1000).getTimezoneOffset();

/** A name as part of a file name: letters, digits, dots, dashes and
 *  underscores, the rest one dash, at most 40 characters. */
export function fileNamePart(name) {
  const s = String(name ?? '').replace(/[^\p{L}\p{N}._-]+/gu, '-').replace(/^[-.]+|[-.]+$/g, '');
  return Array.from(s).slice(0, 40).join('').replace(/[-.]+$/, '');
}

/** "periscope-activity-2026-12-15.csv", with the computer's or the
 *  person's name when it's only theirs. [day] is "YYYY-MM-DD". */
export function exportFileName({ day, computer = null, person = null, format = 'csv' }) {
  const who = fileNamePart(computer ?? person ?? '');
  return `periscope-activity-${day}${who ? `-${who}` : ''}.${format === 'json' ? 'json' : 'csv'}`;
}

/** Today in this browser, as "YYYY-MM-DD". */
export function localDay(now = new Date()) {
  return `${now.getFullYear()}-${two(now.getMonth() + 1)}-${two(now.getDate())}`;
}

/** The columns, in order: the JSON's names, and the file's header row. */
export const columns = () => [
  ['time', t('activityColTime')],
  ['person', t('activityColPerson')],
  ['computer', t('activityColComputer')],
  ['what', t('activityColWhat')],
  ['kind', t('activityColKind')],
  ['details', t('activityColDetails')],
  ['address', t('activityColAddress')],
];

/** One entry as the file has it: the sentence Activity shows, the lines
 *  under it (what changed, and Undone), and where it came from. */
export function exportRow(e, offsetOf = localOffset) {
  const d = e.detail ?? {};
  const details = [...diffLines(e), ...(e.undone ? [t('activityUndone')] : [])];
  return {
    time: isoLocal(e.at, offsetOf(e.at)),
    person: e.actor ?? '',
    computer: e.device ?? (typeof d.host === 'string' ? d.host : ''),
    what: describe(e).text,
    kind: e.kind,
    details: details.join('; '),
    address: e.ip ?? '',
  };
}

/** The entries as a CSV file: the header, then a line each. */
export function exportCsv(events, offsetOf = localOffset) {
  const cols = columns();
  return csvDocument([
    cols.map(([, label]) => label),
    ...events.map((e) => {
      const row = exportRow(e, offsetOf);
      return cols.map(([name]) => row[name]);
    }),
  ]);
}

/** The entries as JSON: the columns, then every field the server gave
 *  (so nothing is lost), but not whether this page offers Undo. */
export function exportJson(events, offsetOf = localOffset) {
  const out = events.map((e) => {
    const o = exportRow(e, offsetOf);
    for (const [k, v] of Object.entries(e)) if (k !== 'undoable' && !(k in o)) o[k] = v;
    return o;
  });
  return JSON.stringify(out, null, 2) + '\n';
}

/** What a page request asks for: the filter, the range, a big page, and
 *  where the last page ended. Values are strings, as a query's are. */
export function exportQuery({ kinds = [], q = '', person = null, device = null }, since, before = null) {
  const p = {};
  if (kinds.length) p.kinds = kinds.join(',');
  if (q.trim()) p.q = q.trim();
  if (person != null) p.person = String(person);
  if (device != null) p.device = String(device);
  if (since != null) p.since = String(since);
  p.limit = String(EXPORT_PAGE);
  if (before != null) p.before = String(before);
  return p;
}

/** Every entry that matches, newest first, through [get] (one page:
 *  query in, the server's answer out). An older server that doesn't know
 *  the range, the page size or one computer's filter still exports right:
 *  its pages are cut at the range and kept to that computer here.
 *  [onProgress] hears the count so far; [signal] stops it between pages. */
export async function fetchAll(get, filter, since, { onProgress, signal } = {}) {
  const out = [];
  let before = null;
  for (;;) {
    if (signal?.aborted) throw new DOMException('Canceled', 'AbortError');
    const r = await get(exportQuery(filter, since, before));
    if (signal?.aborted) throw new DOMException('Canceled', 'AbortError');
    const page = r.events ?? [];
    const kept = filter.device != null && r.device == null ? page.filter((e) => e.device_id === filter.device) : page;
    // Past the range: any entry on the page, kept here or not (an older
    // server's other computers count too), ends it.
    const early = (e) => since != null && (typeof e.at === 'number' ? e.at : 0) < since;
    for (const e of kept) {
      if (early(e)) break;
      out.push(e);
    }
    onProgress?.(out.length);
    const past = page.some(early);
    const last = page.at(-1)?.id;
    // (No id on the last entry: nowhere to go on from.)
    if (!r.more || past || typeof last !== 'number') return out;
    before = last;
  }
}
