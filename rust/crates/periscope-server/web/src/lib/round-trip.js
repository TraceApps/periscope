// A session's round trip, as the app's performance overlay words and grades
// it (lib/features/session/widgets/stats_overlay.dart: rttText, rttLevel).

// A desktop through the server goes two ways: the page's ping to the server
// and the server's own to the computer. Both or nothing, so it's never
// smaller than it is.
export function throughServer(page, computer) {
  if (page == null || computer == null) return null;
  return Math.round(page + computer);
}

// Under a millisecond on a local network.
export const rttText = (ms) => (ms == null ? '–' : ms < 1 ? '<1 ms' : `${ms} ms`);

// Good to 30 ms, fair to 80 (where the browser viewer starts saying why),
// poor beyond.
export const rttLevel = (ms) => (ms == null ? null : ms <= 30 ? 'good' : ms <= 80 ? 'fair' : 'poor');
