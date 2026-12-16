// Run Command's words, the same as the web console's
// (web/src/lib/run-command.js; both are held to
// design/run-command-cases.json). The server decides each computer's state
// (commands.rs); this only says it: its label, its tone, why it wasn't run,
// the summary line, and the time limits.

/// The time limits offered, in seconds; a minute first chosen.
const runTimeouts = <int>[30, 60, 300, 600];
const runTimeoutDefault = 60;

/// How a computer's state looks: a spinner, done, ended badly, or not run (or stopped on purpose).
enum RunTone { busy, ok, bad, off }

const _states = <String, (String, RunTone, String?)>{
  'running': ('runStateRunning', RunTone.busy, null),
  'done': ('runStateDone', RunTone.ok, null),
  'failed': ('runStateFailed', RunTone.bad, null),
  'timed_out': ('runStateTimedOut', RunTone.bad, 'runWhyTimedOut'),
  'stopped': ('runStateStopped', RunTone.off, 'runWhyStopped'),
  'lost': ('runStateLost', RunTone.bad, 'runWhyLost'),
  'error': ('runStateError', RunTone.bad, null),
  'offline': ('runStateOffline', RunTone.off, 'runWhyOffline'),
  'not_allowed': ('runStateNotAllowed', RunTone.off, 'runWhyNotAllowed'),
  'no_user': ('runStateNoUser', RunTone.off, 'runWhyNoUser'),
  'update': ('runStateUpdate', RunTone.off, 'runWhyUpdate'),
};

const _summary = <(String, String)>[
  ('running', 'runSummaryRunning'),
  ('done', 'runSummaryDone'),
  ('failed', 'runSummaryFailed'),
  ('timed_out', 'runSummaryTimedOut'),
  ('stopped', 'runSummaryStopped'),
  ('lost', 'runSummaryLost'),
  ('error', 'runSummaryError'),
  ('offline', 'runSummaryOffline'),
  ('not_allowed', 'runSummaryNotAllowed'),
  ('no_user', 'runSummaryNoUser'),
  ('update', 'runSummaryUpdate'),
];

/// A state's label: its key, and its count (the exit code) or null.
(String, int?) runStateLabel(String state, [int? exit]) {
  if (state == 'failed') {
    return exit == null ? ('runStateFailedPlain', null) : ('runStateFailed', exit);
  }
  return ((_states[state] ?? _states['error']!).$1, null);
}

RunTone runTone(String state) => (_states[state] ?? _states['error']!).$2;

/// Whether it ran there (so it may have printed something to open): not
/// for one that was never run (offline, not allowed, nobody signed in, too
/// old). A stopped one ran.
bool runRan(String state) =>
    !const <String>{'offline', 'not_allowed', 'no_user', 'update'}.contains(state);

/// Why it ended as it did, where that needs saying: a key, or null.
String? runWhy(String state) => (_states[state] ?? _states['error']!).$3;

/// How many of each, in a fixed order.
List<(String, int)> runSummary(Iterable<String> states) {
  final counts = <String, int>{};
  for (final s in states) {
    counts[s] = (counts[s] ?? 0) + 1;
  }
  return <(String, int)>[
    for (final (s, key) in _summary)
      if (counts[s] case final n?) (key, n),
  ];
}

/// Whether any is still running.
bool runGoing(Iterable<String> states) => states.contains('running');

/// The first line of [command], trimmed, at most 120 characters.
String runFirstLine(String command) {
  final trimmed = command.trim();
  final line = trimmed.split('\n').first.trimRight();
  final chars = line.runes.toList();
  final short = String.fromCharCodes(chars.take(120));
  return chars.length > 120 || line.length < trimmed.length ? '$short…' : short;
}

/// What a time limit says: its key and count.
(String, int) runTimeoutLabel(int seconds) => seconds < 60
    ? ('runCommandSeconds', seconds)
    : ('runCommandMinutes', seconds ~/ 60);

/// What Run Command does for a computer, from its listing's `commands`.
enum RunMay { hidden, run, off, update }

RunMay runMay(Object? commands) => switch (commands) {
  null => RunMay.hidden,
  'ok' => RunMay.run,
  'off' => RunMay.off,
  _ => RunMay.update,
};

/// Asked first when it goes to more than one computer.
bool runConfirm(int count) => count > 1;
