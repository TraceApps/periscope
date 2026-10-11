// The command bar's words, the same as the app's
// (lib/features/command/command_query.dart; both are held to
// design/command-cases.json): a computer's name, address or tag finds it,
// and a verb first says what to do with it ("wake kitchen", "files media",
// "page garage").

/** The words that say each verb (the first word typed). */
export const VERB_WORDS = {
  connect: 'connect', open: 'connect', ssh: 'connect', rdp: 'connect', vnc: 'connect',
  wake: 'wake',
  files: 'files', file: 'files', browse: 'files',
  page: 'page', info: 'page', details: 'page',
  share: 'share',
};

const CAN = { connect: 'canConnect', wake: 'canWake', files: 'canFiles', page: 'hasPage', share: 'canShare' };

/** Lower case, accents off, so "Café" is found by "cafe". */
export function fold(s) {
  const from = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyy';
  let out = '';
  for (const ch of String(s ?? '').toLowerCase()) {
    const i = from.indexOf(ch);
    out += i < 0 ? ch : to[i];
  }
  return out;
}

/** The verb the query starts with (and the rest), or connect, unsaid. */
export function parseCommand(query) {
  const q = fold(String(query ?? '').trim());
  const m = /\s/.exec(q);
  const first = m ? q.slice(0, m.index) : q;
  const verb = VERB_WORDS[first];
  if (!verb) return { verb: 'connect', rest: q, said: false };
  return { verb, rest: m ? q.slice(m.index).trim() : '', said: true };
}

// How well one word matches a target: its name first, then its address,
// tags and group; 0 for not at all.
function wordScore(word, t) {
  const name = fold(t.name);
  if (name === word) return 100;
  if (name.startsWith(word)) return 80;
  if (name.split(/[^a-z0-9]+/).some((w) => w.startsWith(word))) return 60;
  if (name.includes(word)) return 40;
  const address = fold(t.address ?? '');
  if (address.startsWith(word) || address.includes(`@${word}`)) return 35;
  if (address.includes(word)) return 30;
  const tags = (t.tags ?? []).map(fold);
  if (tags.some((tag) => tag === word)) return 25;
  if (tags.some((tag) => tag.startsWith(word))) return 20;
  if (fold(t.group ?? '').startsWith(word)) return 15;
  return 0;
}

/** What the bar offers for [query]: each target every word matches, with
 *  the verb said (or connect), where that can be done; best first, then
 *  the most recently used, then by name. [{ verb, target, score }] */
export function matchCommand(query, targets) {
  const { verb, rest, said } = parseCommand(query);
  const words = rest.split(/\s+/).filter(Boolean);
  if (!words.length && !said) return [];
  const out = [];
  for (const t of targets) {
    if (!(t[CAN[verb]] ?? (verb === 'connect'))) continue;
    let score = 0;
    let all = true;
    for (const w of words) {
      const s = wordScore(w, t);
      if (!s) { all = false; break; }
      score += s;
    }
    if (all) out.push({ verb, target: t, score });
  }
  out.sort((a, b) => b.score - a.score || (b.target.lastUsed ?? 0) - (a.target.lastUsed ?? 0)
    || (fold(a.target.name) < fold(b.target.name) ? -1 : fold(a.target.name) > fold(b.target.name) ? 1 : 0));
  return out;
}

/** Whether the query is an address to connect to as it is: an IP address,
 *  a name with a dot, user@host, either with a port. */
export function looksLikeAddress(query) {
  const q = String(query ?? '').trim();
  if (!q || /\s/.test(q) || q.startsWith('@')) return false;
  const host = q.includes('@') ? q.slice(q.indexOf('@') + 1) : q;
  if (!host) return false;
  if (/^\[[0-9a-fA-F:]+\](:\d{1,5})?$/.test(host)) return true;
  const bare = host.replace(/:\d{1,5}$/, '');
  if (/^\d{1,3}(\.\d{1,3}){3}$/.test(bare)) return true;
  // Digits and dots that aren't a whole IP address: a search, not a name.
  if (/^[\d.]+$/.test(bare)) return false;
  // A name: needs a dot (or user@ before it) to be told from a search.
  if (!/^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*$/.test(bare)) return false;
  return bare.includes('.') || q.includes('@');
}
