// The Computers page's search box: plain words match a computer's name,
// system, owner, group and tags; key:value terms narrow it:
//
//   tag:office          tagged office (tag:a,b: either)
//   group:"Home Lab"    in that group
//   os:windows          running that system
//   owner:jay           its owner
//   status:offline      online, offline, in-use, shared, mine, help
//   agent:old           old, current, or part of its version number
//
// A leading - turns a term around: -tag:office is the ones not tagged it.

const KEYS = {
  tag: 'tag', t: 'tag',
  group: 'group', g: 'group',
  os: 'os',
  owner: 'owner', user: 'owner', u: 'owner',
  status: 'status', is: 'status',
  agent: 'agent',
};

/** The search text as terms: { key, values, not } for key:value, and plain words. */
export function parse(query) {
  const terms = [];
  const words = [];
  const re = /(-?)(?:([a-z]+):)?(?:"([^"]*)"|(\S+))/gi;
  for (const m of query.matchAll(re)) {
    const [, minus, key, quoted, bare] = m;
    const value = (quoted ?? bare ?? '').toLowerCase();
    const known = key && KEYS[key.toLowerCase()];
    if (known) {
      if (value) terms.push({ key: known, values: value.split(',').filter(Boolean), not: minus === '-' });
    } else {
      // Not a key we know (a time, an address): all of it is a word.
      words.push(`${minus}${key ? key + ':' : ''}${quoted ?? bare}`.toLowerCase());
    }
  }
  return { terms, words };
}

/** Whether computer [d] fits a term. [system] is its system's name, as shown. */
function fits(d, { key, values }, system) {
  const any = (test) => values.some(test);
  switch (key) {
    case 'tag':
      return any((v) => (d.tags ?? []).includes(v));
    case 'group':
      return any((v) => d.group.toLowerCase().includes(v));
    case 'os':
      return any((v) => `${d.about?.id ?? ''} ${system}`.toLowerCase().includes(v));
    case 'owner':
      return any((v) => d.owner.toLowerCase().includes(v));
    case 'status':
      return any((v) => {
        if (v === 'online') return d.online;
        if (v === 'offline') return !d.online;
        if (v === 'in-use' || v === 'inuse' || v === 'busy') return d.online && !!d.viewer;
        if (v === 'shared') return !d.mine;
        if (v === 'mine') return d.mine;
        if (v === 'help') return d.temporary;
        return false;
      });
    case 'agent':
      return any((v) => {
        if (v === 'old' || v === 'behind' || v === 'outdated') return d.agent === 'behind';
        if (v === 'current' || v === 'latest' || v === 'ok') return d.agent === 'current';
        return (d.agent_version ?? '').toLowerCase().includes(v);
      });
    default:
      return true;
  }
}

/** Whether [d] matches the parsed search. */
export function matches(d, parsed, system) {
  for (const t of parsed.terms) {
    if (fits(d, t, system) === t.not) return false;
  }
  if (parsed.words.length) {
    const text = [d.name, system, d.owner, d.group, ...(d.tags ?? [])].join(' ').toLowerCase();
    for (const w of parsed.words) {
      const not = w.startsWith('-') && w.length > 1;
      if (text.includes(not ? w.slice(1) : w) === not) return false;
    }
  }
  return true;
}

/** [query] with [token] put in, or taken out if it's there (a tag chip's click). */
export function toggle(query, token) {
  const parts = query.split(/\s+/).filter(Boolean);
  const at = parts.findIndex((p) => p.toLowerCase() === token.toLowerCase());
  if (at >= 0) parts.splice(at, 1);
  else parts.push(token);
  return parts.join(' ');
}

/** Whether [token] is in [query]. */
export const has = (query, token) => query.toLowerCase().split(/\s+/).includes(token.toLowerCase());
