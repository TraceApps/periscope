// Something open that leaving the page would lose (an edited host form, as
// the app's editor holds its route with PopScope): the console asks it
// before going elsewhere (Shell's go, the browser's Back and Forward, the
// command bar), and the browser asks before the tab closes or reloads.

const guards = new Set();

/** Registers [guard] ({ held(): true while leaving would lose something,
 *  ask(go): asks the person, calling go() if they let it go }); returns
 *  what takes it away again. */
export function guardLeaving(guard) {
  guards.add(guard);
  return () => guards.delete(guard);
}

/** The first guard holding something, or null. */
export function holding() {
  for (const g of guards) if (g.held()) return g;
  return null;
}

/** Goes ([go]) at once when nothing is held, else asks whoever holds it,
 *  which calls [go] if the person lets it go. Whether it went now. */
export function leave(go) {
  const g = holding();
  if (!g) {
    go();
    return true;
  }
  g.ask(go);
  return false;
}

// Closing or reloading the tab: the browser asks first (its own words).
if (typeof addEventListener === 'function') {
  addEventListener('beforeunload', (e) => {
    if (holding()) e.preventDefault();
  });
}
