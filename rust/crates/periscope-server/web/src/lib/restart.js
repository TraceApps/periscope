// Restart and Reconnect: what the "Restarting" page and a computer's card
// show while it restarts, as the app's restart_wait.dart and the browser
// viewer's <restart-logic> block (one set of cases for all three:
// design/restart-cases.json). The server decides where it has got to
// (restart.rs: shutting_down, starting, back, late); this only words it.

/** Each of the three steps (Shutting down, Starting up, Connecting again):
 *  'done', 'now' or 'todo', for the server's [phase]. */
export function restartSteps(phase) {
  if (phase === 'back') return ['done', 'done', 'now'];
  if (phase === 'starting' || phase === 'late') return ['done', 'now', 'todo'];
  return ['now', 'todo', 'todo'];
}

/** [seconds] as the page counts it: "0:48", "5:00". */
export function restartClock(seconds) {
  const s = Math.max(0, Math.floor(seconds));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}

/** The seconds to show: the server's [elapsed] when read at [readAt] (ms),
 *  counted on to [now] (ms), never back. */
export function restartElapsed(elapsed, readAt, now) {
  return elapsed + Math.max(0, Math.floor((now - readAt) / 1000));
}

/** Power's tiles for one of the server's computers through its own agent,
 *  in order: Sleep, Restart (Restart Normally in Safe Mode), Restart in
 *  Safe Mode (where its agent says it can, and not again from Safe Mode),
 *  Shut Down; Restart alone from a service agent before Power. */
export function agentPowerTiles(d) {
  if (!d?.online) return [];
  if (d.power !== true) return d.runs_as === 'service' ? ['restart'] : [];
  if (d.safe_mode === true) return ['sleep', 'restart_normally', 'shutdown'];
  return d.safe_boot === true ? ['sleep', 'restart', 'restart_safe', 'shutdown'] : ['sleep', 'restart', 'shutdown'];
}

/** The action a tile asks for (Restart Normally is a restart). */
export function tileAction(tile) {
  return tile === 'restart_normally' ? 'restart' : tile;
}

/** Still on its way: neither back nor late. */
export function restartWaiting(r) {
  return r?.phase === 'shutting_down' || r?.phase === 'starting';
}

/** Where a watched restart has got to, from the computer's listing: the
 *  server's [restart] phase, or once the server has let it go (restart
 *  null), back if the computer is [online] and late if not. */
export function restartPhaseNow(restart, online) {
  return restart == null ? (online ? 'back' : 'late') : restart.phase;
}
