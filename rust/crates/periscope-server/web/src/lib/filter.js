// The Computers page's search box: plain words match a computer's name,
// system, owner, group and tags; key:value terms narrow it:
//
//   tag:office          tagged office (tag:a,b: either)
//   group:"Home Lab"    in that group
//   os:windows          running that system
//   owner:jay           its owner
//   status:offline      online, offline, asleep, in-use, shared, mine, help (a
//                       saved host: online, offline, asleep, shared, mine)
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
      return any((v) => (d.tags ?? []).some((t) => t.toLowerCase() === v));
    case 'group':
      return any((v) => d.group.toLowerCase().includes(v));
    case 'os':
      return any((v) => `${d.about?.id ?? ''} ${system}`.toLowerCase().includes(v));
    case 'owner':
      return any((v) => d.owner.toLowerCase().includes(v));
    case 'status':
      return any((v) => {
        if (v === 'online') return d.online;
        if (v === 'offline') return !d.online && !d.can_wake;
        if (v === 'asleep') return !d.online && !!d.can_wake;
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

/** Whether saved host [h] fits a term. [status] is its dot: online, asleep,
 *  offline or unknown. Terms only a computer has (agent:, in-use) leave it out. */
function hostFits(h, { key, values }, status) {
  const any = (test) => values.some(test);
  const o = h.options ?? {};
  switch (key) {
    case 'tag':
      return any((v) => (o.tags ?? []).some((t) => t.toLowerCase() === v));
    case 'group':
      return any((v) => (h.group ?? '').toLowerCase().includes(v));
    case 'os':
      return any((v) => `${o.os?.id ?? ''} ${o.os?.name ?? ''}`.toLowerCase().includes(v));
    case 'owner':
      return any((v) => (h.owner ?? '').toLowerCase().includes(v));
    case 'status':
      return any((v) => {
        if (v === 'online') return status === 'online';
        if (v === 'offline') return status === 'offline';
        if (v === 'asleep') return status === 'asleep';
        if (v === 'shared') return !h.mine;
        if (v === 'mine') return h.mine;
        return false;
      });
    default:
      return false;
  }
}

/** Whether saved host [h] matches the parsed search: words match its name,
 *  address, username, group, protocol, tags and notes. */
export function matchesHost(h, parsed, status) {
  for (const t of parsed.terms) {
    if (hostFits(h, t, status) === t.not) return false;
  }
  if (parsed.words.length) {
    const o = h.options ?? {};
    const text = [h.label, h.address, h.username, h.group, h.protocol, h.owner, o.os?.name, ...(o.tags ?? []), o.notes].filter(Boolean).join(' ').toLowerCase();
    for (const w of parsed.words) {
      const not = w.startsWith('-') && w.length > 1;
      if (text.includes(not ? w.slice(1) : w) === not) return false;
    }
  }
  return true;
}

/** The search term for tag [t] (quoted when it has a space in it). */
export const tagToken = (t) => (/[\s"]/.test(t) ? `tag:"${t.replace(/"/g, '')}"` : `tag:${t}`);

/** The search text in its parts, a quoted value kept whole. */
const parts = (query) => query.match(/(?:[^\s"]+|"[^"]*")+/g) ?? [];

/** [query] with [token] put in, or taken out if it's there (a tag chip's click). */
export function toggle(query, token) {
  const list = parts(query);
  const at = list.findIndex((p) => p.toLowerCase() === token.toLowerCase());
  if (at >= 0) list.splice(at, 1);
  else list.push(token);
  return list.join(' ');
}

/** Whether [token] is in [query]. */
export const has = (query, token) => parts(query.toLowerCase()).includes(token.toLowerCase());

/** Whether a machine in [status] (online, in-use, asleep, offline, or
 *  unknown while it's checked) shows under the Computers page's Status
 *  choice: all, online (in use too), in-use, asleep or offline (off and
 *  nothing can wake it). One still being checked shows under each until
 *  its answer comes, rather than vanishing; In Use is only ever an agent's. */
export function shows(show, status) {
  if (show === 'all') return true;
  if (status === 'unknown' || status === 'untold') return show !== 'in-use';
  if (show === 'online') return status === 'online' || status === 'in-use';
  return status === show;
}
