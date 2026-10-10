// The app's words on the web: t('statusAsleep') is the app's "Asleep", from
// the same entry (lib/l10n/app_en.arb, through tool/strings.py), so the two
// can't drift apart. Placeholders and plurals as the ARB writes them:
//   t('hostsCount', { count: 3 })  "{count, plural, =1{1 computer} other{{count} computers}}"
//   t('hostSharedBy', { owner: 'Jo' })  "Shared by {owner}"
import { STRINGS } from './strings.g.js';

/** The shared string [key], with [args] put in. An unknown key is itself,
 *  so a missing one shows rather than vanishing (a test catches it first). */
export function t(key, args = {}) {
  const text = STRINGS[key];
  if (text === undefined) return key;
  return format(text, args);
}

/** [names] as a sentence's list: "Garage Pi, Studio PC and Media Server"
 *  (the app's andList). */
export function andList(names) {
  if (names.length < 2) return names[0] ?? '';
  return t('listAnd', { rest: names.slice(0, -1).join(', '), last: names.at(-1) });
}

/** [text] with its {placeholders} and {n, plural, ...} filled in. */
export function format(text, args) {
  let out = '';
  let i = 0;
  while (i < text.length) {
    const open = text.indexOf('{', i);
    if (open < 0) {
      out += text.slice(i);
      break;
    }
    out += text.slice(i, open);
    const close = matching(text, open);
    out += fill(text.slice(open + 1, close), args);
    i = close + 1;
  }
  return out;
}

// The index of the } that closes the { at [open].
function matching(text, open) {
  let depth = 0;
  for (let i = open; i < text.length; i++) {
    if (text[i] === '{') depth++;
    else if (text[i] === '}' && --depth === 0) return i;
  }
  return text.length - 1;
}

// One {…}: a name, or "name, plural, =1{…} other{…}".
function fill(inner, args) {
  const comma = inner.indexOf(',');
  if (comma < 0) return String(args[inner.trim()] ?? `{${inner}}`);
  const name = inner.slice(0, comma).trim();
  const rest = inner.slice(comma + 1);
  const kind = rest.slice(0, rest.indexOf(',')).trim();
  if (kind !== 'plural') return String(args[name] ?? '');
  const n = Number(args[name] ?? 0);
  const cases = {};
  let body = rest.slice(rest.indexOf(',') + 1);
  for (;;) {
    const open = body.indexOf('{');
    if (open < 0) break;
    const label = body.slice(0, open).trim();
    const close = matching(body, open);
    cases[label] = body.slice(open + 1, close);
    body = body.slice(close + 1);
  }
  const pick = cases[`=${n}`] ?? (n === 1 ? cases.one : undefined) ?? cases.other ?? '';
  return format(pick.replace(/#/g, String(n)), args);
}
