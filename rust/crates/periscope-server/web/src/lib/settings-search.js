// Settings' search on the web console, as the app's (settings_screen.dart
// _matchesWords, _searchSections): a section matches when every word typed
// starts a word of its name or its other words, case aside. Nothing typed:
// every section.

/** Whether every word of [query] starts a word of [text]. */
export function matchesWords(query, text) {
  const want = String(query ?? '').toLowerCase().split(/\s+/).filter(Boolean);
  const words = String(text ?? '').toLowerCase().split(/[^\p{L}\p{N}]+/u);
  return want.every((q) => words.some((w) => w.startsWith(q)));
}

/** The sections of [sections] ({ title, words }) that [query] finds. */
export function matchSections(sections, query) {
  if (!String(query ?? '').trim()) return sections;
  return sections.filter((s) => matchesWords(query, `${s.title} ${s.words ?? ''}`));
}
