// Saved hosts in and out of files, as the app's import (lib/features/import):
// Microsoft .rdp files, Remmina profiles (.remmina), an OpenSSH client config
// (~/.ssh/config) and Periscope's own host list (this page's export, or the
// hosts of an app backup once it's opened). Small pure functions: each takes
// text and gives hosts in the form POST /api/hosts takes them
// ({ label, protocol, address, port, username, group, auth, options }).
//
// The export (exportHosts) is a JSON file:
//
//   { "format": "periscope-hosts", "version": 1, "created": "<ISO time>",
//     "hosts": [ { "id", "label", "address", "protocol", "port", "username",
//                  "group", "tags", "favorite", "notes", "macAddress",
//                  "authMode", "quality", "resolution", "gateway",
//                  "gatewayUsername", "playAudio", "shareFolder",
//                  "microphone", "viewOnly", "wallpaper", "animations",
//                  "visualStyles", "fontSmoothing", "os",
//                  "options": { what the server keeps, as it keeps it } } ] }
//
// Each host carries the app's own field names (its Host.toJson, which an app
// backup's hosts have too), and the server's options as they are, so a web
// export comes back in whole. Never a password or key: the server has none.

export const FORMAT = 'periscope-hosts';
const PORTS = { ssh: 22, vnc: 5900, rdp: 3389 };

/** Text from a file's bytes: UTF-16 with its byte order mark (as Windows
 *  writes .rdp files), else UTF-8 (with or without its mark). */
export function decodeText(bytes) {
  const b = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  if (b.length >= 2 && b[0] === 0xff && b[1] === 0xfe) return new TextDecoder('utf-16le').decode(b.subarray(2));
  if (b.length >= 2 && b[0] === 0xfe && b[1] === 0xff) return new TextDecoder('utf-16be').decode(b.subarray(2));
  const start = b.length >= 3 && b[0] === 0xef && b[1] === 0xbb && b[2] === 0xbf ? 3 : 0;
  return new TextDecoder('utf-8').decode(b.subarray(start));
}

/** `host`, `host:port` or `[v6]:port`, as [address, port or null]. */
export function hostPort(text) {
  const s = (text ?? '').trim();
  const v6 = /^\[([^\]]+)\](?::(\d+))?$/.exec(s);
  if (v6) return [v6[1], v6[2] ? Number(v6[2]) : null];
  if ((s.match(/:/g) ?? []).length === 1) {
    const i = s.indexOf(':');
    const port = Number(s.slice(i + 1));
    return [s.slice(0, i), Number.isInteger(port) && port > 0 ? port : null];
  }
  return [s, null];
}

const int = (v) => {
  const n = Number.parseInt(v ?? '', 10);
  return Number.isFinite(n) ? n : null;
};

/** A picture size the server keeps ("1920x1080"), or undefined. */
const sizeOf = (w, h) => (w >= 640 && w <= 3840 && h >= 480 && h <= 2160 ? `${w}x${h}` : undefined);

/** The name a file goes by, without its folder or extension. */
export function baseName(fileName) {
  const base = (fileName ?? '').split(/[\\/]/).pop() ?? '';
  const dot = base.lastIndexOf('.');
  return (dot > 0 ? base.slice(0, dot) : base).trim();
}

const clip = (s, n) => [...(s ?? '')].slice(0, n).join('');
const noControl = (s) => (s ?? '').replace(/[\u0000-\u001f\u007f]/g, ' ');

/** A host as POST /api/hosts takes it, with only what the server keeps. */
function host({ label, protocol, address, port, username = '', group = '', auth = 'auto', options = {} }) {
  const o = {};
  for (const [k, v] of Object.entries(options)) if (v !== undefined && v !== null && v !== '') o[k] = v;
  return {
    label: clip(noControl(label || address).trim(), 60) || address,
    protocol,
    address: address.trim(),
    port: Number.isInteger(port) && port > 0 && port < 65536 ? port : PORTS[protocol],
    username: clip(noControl(username).trim(), 64),
    group: clip(noControl(group).trim(), 60),
    auth: protocol === 'rdp' ? auth : 'auto',
    options: o,
  };
}

// .rdp ------------------------------------------------------------------------

/** A Microsoft Remote Desktop file: `name:type:value` lines. */
export function parseRdpFile(text, fileName) {
  const v = {};
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    const a = line.indexOf(':');
    if (a <= 0) continue;
    const b = line.indexOf(':', a + 1);
    if (b < 0) continue;
    v[line.slice(0, a).toLowerCase()] = line.slice(b + 1);
  }
  const full = v['full address'] ?? v['alternate full address'];
  if (!full?.trim()) return null;
  const [address, embedded] = hostPort(full);
  if (!address) return null;
  const gateway = (v.gatewayhostname ?? '').trim();
  const gatewayMode = int(v.gatewayusagemethod) ?? 0;
  // audiomode: 0 plays here, 1 on the remote machine, 2 nowhere.
  const audio = int(v.audiomode);
  return host({
    label: baseName(fileName) || address,
    protocol: 'rdp',
    address,
    port: embedded ?? int(v['server port']) ?? 3389,
    username: v.username ?? '',
    options: {
      size: sizeOf(int(v.desktopwidth), int(v.desktopheight)),
      sound: audio === 0 ? true : audio === 1 || audio === 2 ? false : undefined,
      // gatewayusagemethod 0 and 4 mean "don't use the gateway".
      gateway: gateway && gatewayMode !== 0 && gatewayMode !== 4 ? clip(gateway, 255) : undefined,
    },
  });
}

// Remmina ----------------------------------------------------------------------

/** A Remmina profile: an INI file with a `[remmina]` section. */
export function parseRemmina(text) {
  const v = {};
  let inSection = false;
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (line.startsWith('[')) {
      inSection = line.toLowerCase() === '[remmina]';
      continue;
    }
    const eq = line.indexOf('=');
    if (!inSection || eq <= 0) continue;
    v[line.slice(0, eq).trim().toLowerCase()] = line.slice(eq + 1).trim();
  }
  // SFTP opens as SSH here (its files are under Files).
  const protocol = { RDP: 'rdp', VNC: 'vnc', VNCI: 'vnc', SSH: 'ssh', SFTP: 'ssh' }[(v.protocol ?? '').toUpperCase()];
  if (!protocol) return null;
  let server = v.server ?? '';
  if (!server && protocol === 'ssh') server = v.ssh_server ?? '';
  const [address, port] = hostPort(server);
  if (!address) return null;
  const user = protocol === 'ssh' ? v.username || v.ssh_username : v.username;
  const domain = v.domain ?? '';
  const rdp = protocol === 'rdp';
  return host({
    label: v.name || address,
    protocol,
    address,
    port: port ?? PORTS[protocol],
    username: user ? (domain && rdp ? `${domain}\\${user}` : user) : '',
    group: v.group ?? '',
    options: rdp
      ? {
          size: v.resolution_mode === '2' ? sizeOf(int(v.resolution_width), int(v.resolution_height)) : undefined,
          sound: v.sound === 'local' ? true : v.sound === 'off' || v.sound === 'remote' ? false : undefined,
          gateway: v.gateway_server && v.gateway_usage === '1' ? clip(v.gateway_server, 255) : undefined,
          gateway_user: v.gateway_server && v.gateway_usage === '1' && v.gateway_username ? clip(v.gateway_username, 255) : undefined,
        }
      : {},
  });
}

// OpenSSH config ------------------------------------------------------------------

/** A config line as words: whitespace between them, double quotes around one
 *  with spaces, a `#` word starting a comment; `Key=value` as `Key value`. */
function words(line) {
  const out = [];
  let word = '';
  let quoted = false;
  let any = false;
  for (const ch of line) {
    if (ch === '"') { quoted = !quoted; any = true; continue; }
    if (!quoted && (ch === ' ' || ch === '\t')) {
      if (any) { out.push(word); word = ''; any = false; }
      continue;
    }
    if (!quoted && !any && ch === '#') break;
    word += ch;
    any = true;
  }
  if (any) out.push(word);
  if (!out.length) return out;
  const eq = out[0].indexOf('=');
  if (eq > 0) return [out[0].slice(0, eq), ...[out[0].slice(eq + 1), ...out.slice(1)].filter(Boolean)];
  if (out[1]?.startsWith('=')) return [out[0], ...[out[1].slice(1), ...out.slice(2)].filter(Boolean)];
  return out;
}

const glob = (pattern, text) =>
  new RegExp(`^${[...pattern].map((c) => (c === '*' ? '.*' : c === '?' ? '.' : c.replace(/[.+^${}()|[\]\\]/g, '\\$&'))).join('')}$`).test(text);

/** Whether [alias] is one of a Host line's patterns (and none of its `!` ones). */
function matchesHost(alias, patterns) {
  const name = alias.toLowerCase();
  let matched = false;
  for (const p of patterns) {
    const negated = p.startsWith('!');
    if (glob((negated ? p.slice(1) : p).toLowerCase(), name)) {
      if (negated) return false;
      matched = true;
    }
  }
  return matched;
}

/** The hosts an OpenSSH client config names, resolved as ssh does: the first
 *  value of each setting wins, from every block whose Host patterns match (so
 *  `Host *` defaults at the end fill in the rest). Only concrete names become
 *  hosts (`Host *.lab` has none); Match blocks and Include are left out. */
export function parseSshConfig(text) {
  const lines = text.split(/\r?\n/).map(words).filter((w) => w.length >= 2);
  const aliases = [];
  const seen = new Set();
  for (const [name, ...args] of lines) {
    if (name.toLowerCase() !== 'host') continue;
    for (const p of args) {
      if (p.startsWith('!') || p.includes('*') || p.includes('?')) continue;
      if (!seen.has(p.toLowerCase())) { seen.add(p.toLowerCase()); aliases.push(p); }
    }
  }
  const out = [];
  const machines = new Set();
  for (const alias of aliases) {
    const first = {};
    let applies = true;
    let inMatch = false;
    for (const [name, ...args] of lines) {
      const key = name.toLowerCase();
      if (key === 'host') { inMatch = false; applies = matchesHost(alias, args); continue; }
      if (key === 'match') { inMatch = true; continue; }
      if (!inMatch && applies && !(key in first)) first[key] = args;
    }
    const hostName = (first.hostname?.join(' ') ?? alias).replace(/%h/g, alias).replace(/%%/g, '%');
    const port = int(first.port?.[0]) ?? 22;
    const user = first.user?.join(' ') ?? '';
    // Two names for the same machine and account are one host.
    const id = `${hostName.toLowerCase()}:${port}:${user}`;
    if (machines.has(id) || !hostName || /\s/.test(hostName)) continue;
    machines.add(id);
    out.push(host({ label: alias, protocol: 'ssh', address: hostName, port, username: user }));
  }
  return out;
}

// Periscope's own ------------------------------------------------------------------

const APP_TO_OPTION = {
  quality: 'quality', gateway: 'gateway', gatewayUsername: 'gateway_user', playAudio: 'sound', shareFolder: 'drive',
  microphone: 'microphone', wallpaper: 'wallpaper', animations: 'animations', visualStyles: 'visual_styles', fontSmoothing: 'font_smoothing',
};

/** The app's sign-in security name as the server keeps it. */
const authOf = (mode) => ({ tlsOnly: 'tls', nla: 'nla' })[mode] ?? 'auto';

/** One host of a Periscope host list (the app's field names), or null for one
 *  this server can't keep (an agent computer, say). */
function fromPeriscope(h) {
  if (!h || typeof h !== 'object' || typeof h.address !== 'string' || !h.address.trim()) return null;
  const protocol = { ssh: 'ssh', sftp: 'ssh', vnc: 'vnc', rdp: 'rdp' }[h.protocol];
  if (!protocol) return null;
  // This page's own export: the options as the server kept them.
  if (h.options && typeof h.options === 'object' && !Array.isArray(h.options)) {
    const { wake_via: _, ...options } = h.options;
    return host({ label: h.label, protocol, address: h.address, port: Number(h.port), username: h.username ?? '', group: h.group ?? '', auth: authOf(h.authMode), options });
  }
  const desktop = protocol !== 'ssh';
  const o = {};
  if (desktop) {
    for (const [from, to] of Object.entries(APP_TO_OPTION)) {
      const v = h[from];
      if (v === null || v === undefined || v === '') continue;
      // Gateway and sound are an RDP host's.
      if (protocol !== 'rdp' && ['gateway', 'gatewayUsername', 'playAudio', 'shareFolder', 'microphone'].includes(from)) continue;
      o[to] = typeof v === 'string' ? clip(v, 255) : v;
    }
    const m = /^(\d{3,4})x(\d{3,4})$/.exec(h.resolution ?? '');
    if (m) o.size = sizeOf(Number(m[1]), Number(m[2]));
    if (h.viewOnly === true) o.view_only = true;
    if (!['auto', 'best', 'balanced', 'bandwidth'].includes(o.quality)) delete o.quality;
  }
  if (typeof h.macAddress === 'string' && h.macAddress.replace(/[^0-9a-f]/gi, '').length === 12) o.mac = h.macAddress;
  if (h.favorite === true) o.favorite = true;
  if (typeof h.notes === 'string' && h.notes.trim()) o.notes = clip(h.notes.trim(), 1000);
  const tags = Array.isArray(h.tags) ? [...new Set(h.tags.filter((t) => typeof t === 'string' && t.trim()).map((t) => clip(t.trim(), 40)))].slice(0, 20) : [];
  if (tags.length) o.tags = tags;
  if (h.os && typeof h.os.id === 'string' && /^[a-z0-9._-]{1,40}$/.test(h.os.id) && typeof h.os.name === 'string') o.os = { id: h.os.id, name: clip(h.os.name.replace(/\n/g, ' '), 80) };
  return host({
    label: h.label, protocol, address: h.address, port: Number(h.port), username: h.username ?? '', group: h.group ?? '',
    auth: authOf(h.authMode), options: o,
  });
}

/** The hosts in a Periscope host list: this page's export, or an app
 *  backup's opened JSON. Null for any other JSON. */
export function parsePeriscopeJson(text) {
  let j;
  try { j = JSON.parse(text); } catch { return null; }
  if (!j || typeof j !== 'object' || !['periscope-hosts', 'periscope-backup'].includes(j.format) || !Array.isArray(j.hosts)) return null;
  return j.hosts.map(fromPeriscope).filter(Boolean);
}

// Any of them ------------------------------------------------------------------------

/** What a file holds: { source, hosts }, or null when it's none of the kinds
 *  above. [source] is rdp, remmina, ssh-config or periscope. */
export function readImport(text, fileName = '') {
  const trimmed = text.trimStart();
  if (trimmed.startsWith('{')) {
    const hosts = parsePeriscopeJson(text);
    return hosts ? { source: 'periscope', hosts } : null;
  }
  if (/^\s*\[remmina\]/im.test(text)) {
    const h = parseRemmina(text);
    return h ? { source: 'remmina', hosts: [h] } : null;
  }
  if (/^\s*full address:s:/im.test(text)) {
    const h = parseRdpFile(text, fileName);
    return h ? { source: 'rdp', hosts: [h] } : null;
  }
  if (/^\s*Host\s*=?\s*\S/im.test(text)) {
    const hosts = parseSshConfig(text);
    return hosts.length ? { source: 'ssh-config', hosts } : null;
  }
  return null;
}

/** The key two hosts share when they're the same machine, service and account. */
export const sameKey = (h) => `${h.protocol}\u0000${h.address.trim().toLowerCase()}\u0000${Number(h.port)}\u0000${(h.username ?? '').trim().toLowerCase()}`;

/** [found] marked against [saved] (and each other): { host, duplicate }. */
export function markDuplicates(found, saved) {
  const have = new Set(saved.map(sameKey));
  return found.map((h) => {
    const key = sameKey(h);
    const duplicate = have.has(key);
    have.add(key);
    return { host: h, duplicate };
  });
}

/** [hosts] (as GET /api/hosts gives them, the person's own) as an export file's text. */
export function exportHosts(hosts, now = new Date()) {
  const list = hosts.map((h) => {
    const o = h.options ?? {};
    const rdp = h.protocol === 'rdp';
    const desktop = h.protocol !== 'ssh';
    return {
      id: h.client ?? String(h.id),
      label: h.label,
      address: h.address,
      protocol: h.protocol,
      port: h.port,
      username: h.username || null,
      group: h.group || null,
      tags: o.tags ?? [],
      favorite: o.favorite === true,
      notes: o.notes ?? null,
      macAddress: o.mac ?? null,
      authMode: rdp ? ({ tls: 'tlsOnly', nla: 'nla' }[h.auth] ?? 'auto') : 'auto',
      quality: desktop ? (o.quality ?? null) : null,
      resolution: desktop ? (o.size || null) : null,
      gateway: rdp ? (o.gateway || null) : null,
      gatewayUsername: rdp ? (o.gateway_user || null) : null,
      playAudio: rdp ? (o.sound ?? null) : null,
      shareFolder: rdp ? (o.drive ?? null) : null,
      microphone: rdp ? (o.microphone ?? null) : null,
      viewOnly: desktop && o.view_only === true,
      wallpaper: desktop ? (o.wallpaper ?? null) : null,
      animations: desktop ? (o.animations ?? null) : null,
      visualStyles: desktop ? (o.visual_styles ?? null) : null,
      fontSmoothing: desktop ? (o.font_smoothing ?? null) : null,
      os: o.os ?? null,
      options: o,
    };
  });
  return `${JSON.stringify({ format: FORMAT, version: 1, created: now.toISOString(), hosts: list }, null, 2)}\n`;
}
