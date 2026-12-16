// Run Command's words, the same as the app's
// (lib/features/server/manage/run_command.dart; both are held to
// design/run-command-cases.json). The server decides each computer's state
// (commands.rs); this only says it: its label, its tone, why it wasn't run,
// the summary line, and the time limits.

/** The time limits offered, in seconds; a minute first chosen. */
export const RUN_TIMEOUTS = [30, 60, 300, 600];
export const RUN_TIMEOUT_DEFAULT = 60;

const STATES = {
  running: ['runStateRunning', 'busy', null],
  done: ['runStateDone', 'ok', null],
  failed: ['runStateFailed', 'bad', null],
  timed_out: ['runStateTimedOut', 'bad', 'runWhyTimedOut'],
  stopped: ['runStateStopped', 'off', 'runWhyStopped'],
  lost: ['runStateLost', 'bad', 'runWhyLost'],
  error: ['runStateError', 'bad', null],
  offline: ['runStateOffline', 'off', 'runWhyOffline'],
  not_allowed: ['runStateNotAllowed', 'off', 'runWhyNotAllowed'],
  no_user: ['runStateNoUser', 'off', 'runWhyNoUser'],
  update: ['runStateUpdate', 'off', 'runWhyUpdate'],
};

const SUMMARY = [
  ['running', 'runSummaryRunning'],
  ['done', 'runSummaryDone'],
  ['failed', 'runSummaryFailed'],
  ['timed_out', 'runSummaryTimedOut'],
  ['stopped', 'runSummaryStopped'],
  ['lost', 'runSummaryLost'],
  ['error', 'runSummaryError'],
  ['offline', 'runSummaryOffline'],
  ['not_allowed', 'runSummaryNotAllowed'],
  ['no_user', 'runSummaryNoUser'],
  ['update', 'runSummaryUpdate'],
];

/** A state's label: [key, its count (the exit code) or null]. */
export function runStateLabel(state, exit = null) {
  if (state === 'failed') return exit == null ? ['runStateFailedPlain', null] : ['runStateFailed', exit];
  return [(STATES[state] ?? STATES.error)[0], null];
}

/** busy (a spinner), ok, bad, or off (it wasn't run, or was stopped on purpose). */
export function runTone(state) {
  return (STATES[state] ?? STATES.error)[1];
}

/** Whether it ran there (so it may have printed something to open): not
 * for one that was never run (offline, not allowed, nobody signed in, too
 * old). A stopped one ran. */
export function runRan(state) {
  return !['offline', 'not_allowed', 'no_user', 'update'].includes(state);
}

/** Why it ended as it did, where that needs saying: a key, or null. */
export function runWhy(state) {
  return (STATES[state] ?? STATES.error)[2];
}

/** How many of each, in a fixed order: [[key, count], ...]. */
export function runSummary(states) {
  const counts = {};
  for (const s of states) counts[s] = (counts[s] ?? 0) + 1;
  return SUMMARY.filter(([s]) => counts[s]).map(([s, key]) => [key, counts[s]]);
}

/** Whether any is still running. */
export const runGoing = (states) => states.includes('running');

/** The first line of [command], trimmed, at most 120 characters. */
export function runFirstLine(command) {
  const trimmed = (command ?? '').trim();
  const line = trimmed.split('\n')[0].trimEnd();
  const chars = [...line];
  const short = chars.slice(0, 120).join('');
  return chars.length > 120 || line.length < trimmed.length ? `${short}…` : short;
}

/** What a time limit says: [key, count]. */
export function runTimeoutLabel(seconds) {
  return seconds < 60 ? ['runCommandSeconds', seconds] : ['runCommandMinutes', seconds / 60];
}

/** What Run Command does for a computer, from its listing's `commands`:
 *  hidden, run, off (turned off there) or update (its agent's too old). */
export function runMay(commands) {
  if (commands == null) return 'hidden';
  return commands === 'ok' ? 'run' : commands === 'off' ? 'off' : 'update';
}

/** Asked first when it goes to more than one computer. */
export const runConfirm = (count) => count > 1;
