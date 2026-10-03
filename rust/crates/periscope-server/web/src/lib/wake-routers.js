// Your Wake Routers (Account > Wake Routers), the same list as the app's
// Settings > Wake (lib/features/wake/wake_router.dart): saved SSH hosts that
// wake machines on the networks they serve, the first also for machines on
// none of them. Kept with your account as a pref (prefs.rs), the newest
// change winning, so the app and this page follow each other.

import { api } from './api.js';

/** When the list was last changed, as the server last said. */
let keptAt = 0;

/** The list as the server keeps it: [{ id, networks: ['a.b.c.d/n'], manual? }]. */
export async function loadRouters() {
  const r = (await api('GET', '/me/prefs')).prefs?.wake_routers;
  keptAt = r?.at ?? 0;
  return Array.isArray(r?.v) ? r.v : [];
}

/** Keeps [list] as the routers, as a change made now (and newer than the one
 *  kept, even on a clock that's behind). Returns the list kept. */
export async function saveRouters(list) {
  const at = Math.max(Date.now(), keptAt + 1);
  const clean = list.map((r) => ({ id: r.id, networks: [...(r.networks ?? [])], ...(r.manual ? { manual: true } : {}) }));
  const kept = (await api('PUT', '/me/prefs', { prefs: { wake_routers: { v: clean, at } } })).prefs?.wake_routers;
  keptAt = kept?.at ?? at;
  return Array.isArray(kept?.v) ? kept.v : clean;
}

/** `192.168.1.7` as a number, or null if it isn't a dotted IPv4 address. */
export function ipv4ToInt(text) {
  const p = String(text ?? '').trim().split('.');
  if (p.length !== 4) return null;
  let n = 0;
  for (const part of p) {
    if (!/^\d{1,3}$/.test(part) || Number(part) > 255) return null;
    n = n * 256 + Number(part);
  }
  return n;
}

const intToIpv4 = (n) => [24, 16, 8, 0].map((s) => Math.floor(n / 2 ** s) % 256).join('.');

/** The network `a.b.c.d/n` holding [ip], as the app writes it. */
function around(ip, prefix) {
  const size = 2 ** (32 - prefix);
  return `${intToIpv4(Math.floor(ip / size) * size)}/${prefix}`;
}

/** `192.168.1.0/24`, `192.168.1.7/24` (taken as its network) or a bare
 *  address (a /32), as the app's Ipv4Net.tryParse; null if it's none. */
export function parseNetwork(text) {
  const parts = text.trim().split('/');
  if (parts.length > 2) return null;
  const ip = ipv4ToInt(parts[0]);
  const prefix = parts.length === 2 ? (/^\d{1,2}$/.test(parts[1]) ? Number(parts[1]) : null) : 32;
  if (ip === null || prefix === null || prefix > 32) return null;
  return around(ip, prefix);
}

/** Networks typed one per line (or separated by commas or spaces), or null
 *  if any of them isn't one (the app's parseNetworkList). */
export function parseNetworkList(text) {
  const nets = [];
  for (const part of text.split(/[\s,]+/)) {
    if (!part) continue;
    const n = parseNetwork(part);
    if (n === null) return null;
    if (!nets.includes(n)) nets.push(n);
  }
  return nets;
}

/** The networks [entry] serves: its own, or its router's address's /24. */
export function servedNetworks(entry, address) {
  if (entry.networks?.length) return entry.networks;
  const ip = ipv4ToInt(address);
  return ip === null ? [] : [around(ip, 24)];
}

/** A guess at a router's address: .1 of an address's /24 (the app's
 *  routerAddressNear). Only a starting point for the form. */
export function routerAddressNear(address) {
  const p = String(address ?? '').trim().split('.');
  if (p.length !== 4 || p.some((x) => !/^\d+$/.test(x))) return '';
  return `${p[0]}.${p[1]}.${p[2]}.1`;
}

/** What the router form says in its notes, as the app's (wakeRouterNote). */
export const ROUTER_NOTE = "Wakes machines and finds their addresses. Turn on SSH in the router's settings (on ASUS: Administration > System).";

/** Between Account and the hosts' form, which is on Computers: a router to
 *  add as a new host (`add: { near }`), or a router's host to edit (`edit`,
 *  its id); and back on Account, a new router to read the networks of
 *  (`detect`, its id as the list keeps it). */
export const handoff = { add: null, edit: null, detect: null };

/** Goes to [path] in this page, as the sidebar does. */
export function goTo(path) {
  scrollTo(0, 0);
  history.pushState(null, '', path);
  dispatchEvent(new PopStateEvent('popstate'));
}
