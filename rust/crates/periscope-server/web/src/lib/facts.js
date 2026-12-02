// A computer's page, About This Computer: what it is, in titled groups
// (Software, Hardware, Storage, Network, Streaming), the same as the app's
// (lib/features/server/manage/about_facts.dart, tested on the same
// computer). Each fact is { label, value, lines?, share?, tag?, mono? }:
// [share] the part used (a bar), [tag] a word beside the label.
import { andList, t } from './i18n.js';
import { bytes } from './health.js';
import { systemName } from './os.js';

/** The account a service runs as, which isn't a person signed in. */
const SERVICE_ACCOUNTS = /^(system|root|localsystem)$/i;

/** Encoders by FFmpeg's name: what they're called, and whether the
 *  graphics card does the work. */
const ENCODERS = {
  nvenc: ['NVIDIA NVENC', true],
  amf: ['AMD AMF', true],
  qsv: ['Intel Quick Sync', true],
  vaapi: ['VA-API', true],
  mf: ['Media Foundation', true],
  mf_software: ['Media Foundation', false],
  libopenh264: ['OpenH264', false],
  libx264: ['x264', false],
};

/** How the picture is encoded, from the encoders the agent last used
 *  ("h264_nvenc", "hevc_nvenc"): "H.264 and H.265 on the graphics card
 *  (NVIDIA NVENC)". An agent from before says it in its own words. */
export function encoderText(about) {
  const used = about?.video_encoder;
  if (!Array.isArray(used) || used.length === 0) return about?.encoder || null;
  const groups = [];
  for (const name of used) {
    const m = /^(h264|hevc)_(.+)$/.exec(name);
    const codec = m?.[1] === 'hevc' ? 'H.265' : 'H.264';
    const [via, card] = ENCODERS[m?.[2]] ?? [m?.[2] ?? name, false];
    let g = groups.find((x) => x.via === via && x.card === card);
    if (!g) groups.push((g = { via, card, codecs: [] }));
    if (!g.codecs.includes(codec)) g.codecs.push(codec);
  }
  return groups
    .map((g) => (g.card
      ? t('deviceEncoderHardware', { codecs: andList(g.codecs), via: g.via })
      : t('deviceEncoderSoftware', { codecs: andList(g.codecs), via: g.via })))
    .join('; ');
}

/** Whether [ip] is an address the internet sees (not a home, office or
 *  carrier network's own). */
export function isPublic(ip) {
  if (!ip) return false;
  if (ip.includes(':')) return !/^(::1$|f[cd]|fe[89ab])/i.test(ip);
  const parts = ip.split('.').map(Number);
  if (parts.length !== 4 || parts.some((p) => !Number.isInteger(p) || p < 0 || p > 255)) return false;
  const [a, b] = parts;
  return !(a === 10 || a === 127 || (a === 172 && b >= 16 && b < 32) || (a === 192 && b === 168)
    || (a === 100 && b >= 64 && b < 128) || (a === 169 && b === 254));
}

/** A disk's name: Windows by letter and volume name, Linux by its label
 *  as a file manager names it (the one the system is on tagged System);
 *  without a label, the system's disk, the home folder's, or the folder
 *  it's at. */
export function diskName(disk) {
  const path = disk.path ?? '';
  const letter = /^([A-Za-z]:)[\\/]?$/.exec(path);
  const label = disk.label?.trim();
  if (letter) return `${letter[1].toUpperCase()}${label ? ` ${label}` : ''}`;
  if (label) return label;
  if (path === '/') return t('deviceDiskSystem');
  if (path === '/home' || path.startsWith('/home/')) return t('deviceDiskHome');
  return path.split('/').filter(Boolean).pop() ?? path;
}

const netKind = (kind) => ({
  wired: t('deviceNetWired'), wifi: t('deviceNetWifi'), vpn: t('deviceNetVpn'), virtual: t('deviceNetVirtual'),
})[kind] ?? null;

/** How long it's been up since [boot] (seconds since 1970). */
export function uptimeText(boot, now = new Date()) {
  const s = Math.max(0, Math.floor(now / 1000) - boot);
  const days = Math.floor(s / 86400);
  const hours = Math.floor((s % 86400) / 3600);
  const minutes = Math.floor((s % 3600) / 60);
  if (days) return t('deviceUptimeDays', { days, hours });
  if (hours) return t('deviceUptimeHours', { hours, minutes });
  return t('deviceUptimeMinutes', { minutes });
}

/** A moment (seconds since 1970) as "Oct 11, 6:34 AM", with the year when
 *  it isn't this one's. */
export function momentText(at, now = new Date()) {
  const when = new Date(at * 1000);
  const year = when.getFullYear() === now.getFullYear() ? {} : { year: 'numeric' };
  const day = when.toLocaleDateString('en-US', { month: 'short', day: 'numeric', ...year });
  // A plain space before AM, as the app says it (browsers put a narrow one).
  const time = when.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' }).replace(/\u202f/g, ' ');
  return `${day}, ${time}`;
}

/** A response time's number: tenths under 10 ("0.3", "3.3"), whole
 *  above ("24"). */
export function msNumber(ms) {
  return ms < 10 ? ms.toFixed(1) : `${Math.round(ms)}`;
}

/** A response time in words: "0.3 ms", "24 ms", "No answer". */
export function msText(ms) {
  if (ms == null) return t('deviceResponseNone');
  return t('deviceResponseMs', { ms: msNumber(ms) });
}

/** Ping's result in words: { summary, lost } ("Lowest 21 ms, average 24
 *  ms, highest 30 ms", "None lost"), or { summary: null } when none came. */
export function pingSummary(replies) {
  const got = replies.filter((r) => r != null);
  const lost = t('pingLost', { count: replies.length - got.length, total: replies.length });
  if (!got.length) return { summary: null, lost };
  const average = got.reduce((a, b) => a + b, 0) / got.length;
  return {
    summary: t('pingSummary', { low: msText(Math.min(...got)), average: msText(average), high: msText(Math.max(...got)) }),
    lost,
  };
}

/** The address a computer is checked and woken at, as the server picks it:
 *  its first wired IPv4 address, else its first Wi-Fi one. */
export function wakeAddress(machine) {
  const v4 = (x) => /^\d+\.\d+\.\d+\.\d+$/.test(x.address ?? '');
  const nets = (machine?.addresses ?? []).filter((x) => (x.kind === 'wired' || x.kind === 'wifi') && v4(x));
  return (nets.find((x) => x.kind === 'wired') ?? nets[0])?.address ?? null;
}

/** Where a server's computer [d] (from /api/devices/{id}) is woken:
 *  { address, mac }, the server's own choice (`wake`, which counts the
 *  network cards it remembers, so a computer last on Wi-Fi alone is still
 *  woken on its wired card), else, from an older server, chosen here from
 *  what its agent last reported. The app's computerWakeAddress
 *  (lib/features/wake/wake_job.dart) says the same. */
export function computerWakeTarget(d) {
  const w = d?.wake;
  if (w && (w.address || w.mac)) return { address: w.address ?? null, mac: w.mac ?? null };
  const address = wakeAddress(d?.machine);
  const nets = (d?.machine?.addresses ?? []).filter((x) => x.kind === 'wired' || x.kind === 'wifi');
  const mac = nets.find((x) => x.address === address)?.mac ?? nets.find((x) => x.mac)?.mac ?? null;
  return { address, mac };
}

/** [d] (a computer from /api/devices/{id}) as titled groups of facts. */
export function aboutSections(d, now = new Date()) {
  const a = d.about ?? {};
  const m = d.machine ?? {};
  const fact = (label, value, more = {}) => ({ label, value, ...more });
  const used = (total, free) => (total > 0 ? Math.min(1, Math.max(0, 1 - free / total)) : null);

  const software = [fact(t('deviceSystem'), systemName(a) || t('computerNotKnown'))];
  if (a.desktop) software.push(fact(t('deviceDesktop'), a.session ? `${a.desktop} (${a.session})` : a.desktop));
  if (a.kernel) {
    const build = a.id === 'windows' ? /^Windows build (.+)$/.exec(a.kernel) : null;
    software.push(build ? fact(t('deviceBuild'), build[1]) : fact(t('deviceKernel'), a.kernel));
  }
  if (a.host) software.push(fact(t('deviceComputerName'), a.host));
  if ('signed_in' in m) software.push(fact(t('deviceSignedInUser'), m.signed_in || t('deviceSignedInNobody')));
  else if (m.user && !SERVICE_ACCOUNTS.test(m.user)) software.push(fact(t('deviceSignedInUser'), m.user));
  if (m.boot && d.online) software.push(fact(t('deviceUptime'), uptimeText(m.boot, now)));

  const hardware = [];
  if (m.model) hardware.push(fact(t('deviceModel'), m.model));
  if (m.cpu) hardware.push(fact(t('deviceProcessor'), m.cores ? `${m.cpu}, ${t('deviceCores', { count: m.cores })}` : m.cpu));
  if (a.arch) hardware.push(fact(t('deviceArchitecture'), a.arch));
  if (a.gpu) hardware.push(fact(t('deviceGraphics'), a.gpu));
  if (m.memory) {
    hardware.push(m.memory_free != null
      ? fact(t('deviceMemory'), t('deviceMemoryUsed', { free: bytes(m.memory_free), total: bytes(m.memory) }), { share: used(m.memory, m.memory_free) })
      : fact(t('deviceMemory'), bytes(m.memory)));
  }
  if (m.battery) {
    hardware.push(fact(t('deviceBattery'), m.battery.charging
      ? t('deviceBatteryCharging', { level: `${m.battery.level}` })
      : t('deviceBatteryLevel', { level: `${m.battery.level}` })));
  }

  const storage = [...(m.disks ?? [])]
    // The system's first, then by path, as the app sorts them (character by
    // character).
    .sort((x, y) => Number(!!y.system) - Number(!!x.system)
      || ((x.path ?? '') < (y.path ?? '') ? -1 : (x.path ?? '') > (y.path ?? '') ? 1 : 0))
    .map((disk) => fact(diskName(disk), t('deviceMemoryUsed', { free: bytes(disk.free ?? 0), total: bytes(disk.size ?? 0) }), {
      share: used(disk.size ?? 0, disk.free ?? 0),
      tag: disk.system ? t('deviceDiskSystemBadge') : null,
      path: disk.path,
    }));

  const network = [];
  const nets = [];
  for (const x of m.addresses ?? []) {
    let n = nets.find((y) => y.name === x.network);
    if (!n) nets.push((n = { name: x.network, kind: x.kind, mac: x.mac, addresses: [] }));
    n.addresses.push(x.address);
  }
  for (const n of nets) {
    network.push(fact(n.name, n.addresses[0] ?? '', {
      lines: [...n.addresses, ...(n.mac ? [`MAC ${n.mac}`] : [])],
      tag: netKind(n.kind),
      mono: true,
    }));
  }
  // How quickly it answers the server: the latest, and the last hour.
  const latency = d.online ? (d.latency ?? []) : [];
  if (latency.length) {
    const latest = [...latency].reverse().find(([, ms]) => ms != null);
    network.push(fact(t('deviceResponseTime'), msText(latest ? latest[1] : null), { chart: latency, ping: true }));
  }
  // Offline here: something on its network can check whether it's there,
  // for whoever may wake it (the others just see it isn't connected).
  const address = wakeAddress(m);
  if (!d.online && address) network.push(fact(t('deviceResponseTime'), t('deviceResponseOffline'), d.manage ? { probe: address } : {}));
  if (d.address) network.push(fact(isPublic(d.address) ? t('devicePublicAddress') : t('deviceConnectsFrom'), d.address, { mono: true }));
  network.push(fact(t('deviceLastSeen'), d.online ? t('computerNow') : d.last_seen ? momentText(d.last_seen, now) : t('manageNever')));

  const streaming = [];
  const encoder = encoderText(a);
  if (encoder) streaming.push(fact(t('deviceVideoEncoder'), encoder));

  return [
    { key: 'software', title: t('computerSectionSoftware'), facts: software },
    { key: 'hardware', title: t('computerSectionHardware'), facts: hardware },
    { key: 'storage', title: t('computerSectionStorage'), facts: storage },
    { key: 'network', title: t('computerSectionNetwork'), facts: network },
    { key: 'streaming', title: t('computerSectionStreaming'), facts: streaming },
  ].filter((s) => s.facts.length > 0);
}

/** Who can wake an asleep computer that isn't [d]'s viewer's to wake: its
 *  owner by name, or "its owner" when the name isn't known (the app's
 *  computer page says the same). */
export function computerWakeBy(owner) {
  const name = (owner ?? '').trim();
  return name ? t('computerWakeByOwner', { owner: name }) : t('computerWakeByOwnerNoName');
}
