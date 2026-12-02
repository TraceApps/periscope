// Power and files for a remote desktop host go through SSH to the same
// machine, as the app's (power.dart powerRouteFor, files_host.dart
// filesHostFor), and the actions a machine can be asked for are the
// server's (terminal_tools.rs actions_for).

import { sameMachine } from './same-machine.js';

/** The saved SSH host that reaches [host]'s machine (itself when it's one),
 *  or null: power needs one. Your own first, then one shared with you. */
export function powerRouteFor(hosts, host) {
  if (!host) return null;
  if (host.protocol === 'ssh') return host;
  // Not an SSH host that the keys say is another machine at the same
  // address (same-machine.js), which would be the one switched off.
  const all = hosts ?? [];
  const found = all.filter((h) => h.protocol === 'ssh' && sameMachine(all, host, h, (x) => x.fingerprint ?? null));
  return found.find((h) => h.mine !== false) ?? found[0] ?? null;
}

/** Whose files Browse Files opens for [host]: its saved SSH host, else the
 *  host itself over SSH on port 22 (the server signs in there). */
export function filesHostFor(hosts, host) {
  return powerRouteFor(hosts, host) ?? host;
}

const ROUTERS = ['asus', 'ddwrt', 'openwrt', 'turrisos', 'ubiquiti', 'edgeos', 'pfsense', 'opnsense', 'firewalla'];
const NAS = ['synology', 'qnap'];
const NO_SHELL = ['mikrotik', 'cisco', 'huawei', 'fortinet'];

/** What a machine running [os] can be asked to do: routers only restart,
 *  NAS boxes restart or shut down, network gear with its own command line
 *  nothing. */
export function powerActionsFor(os) {
  if (NO_SHELL.includes(os)) return [];
  if (ROUTERS.includes(os)) return ['restart'];
  if (NAS.includes(os)) return ['restart', 'shutdown'];
  return ['sleep', 'restart', 'shutdown'];
}

/** What Power can do for one of the server's computers through its own
 *  agent, as the app's agentPowerFor (power.dart): 'all' (Sleep, Restart,
 *  Shut Down), 'restart' (a service agent from before Power: Restart only),
 *  'old' (an agent from before Power: update it first) or 'offline' (not
 *  connected, so its agent can't be asked). */
export function agentPowerFor(device) {
  if (!device?.online) return 'offline';
  if (device.power === true) return 'all';
  return device.runs_as === 'service' ? 'restart' : 'old';
}
