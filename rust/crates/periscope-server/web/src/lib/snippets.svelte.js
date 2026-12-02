// Snippets: commands sent often, one tap away in any terminal. Kept in this
// browser, as the app keeps its own on each device (snippets.dart), with
// the same fields and the same rule for what's sent.

const KEY = 'periscope-snippets';

function read() {
  try {
    const raw = JSON.parse(localStorage.getItem(KEY) ?? '[]');
    return Array.isArray(raw) ? raw.filter((s) => s && typeof s.command === 'string') : [];
  } catch {
    return [];
  }
}

export const snippets = $state({ list: read() });

function save() {
  try { localStorage.setItem(KEY, JSON.stringify(snippets.list)); } catch { /* private window */ }
}

export function addSnippet(name, command, run = true) {
  snippets.list = [...snippets.list, { id: crypto.randomUUID?.() ?? String(Date.now()), name: name.trim(), command, run }];
  save();
}

export function updateSnippet(id, name, command, run) {
  snippets.list = snippets.list.map((s) => (s.id === id ? { ...s, name: name.trim(), command, run } : s));
  save();
}

export function removeSnippet(id) {
  snippets.list = snippets.list.filter((s) => s.id !== id);
  save();
}

// Puts [snippet] back where it was ([index]) after a delete: Undo.
export function putBackSnippet(snippet, index) {
  if (snippets.list.some((s) => s.id === snippet.id)) return;
  const list = [...snippets.list];
  list.splice(Math.max(0, Math.min(index, list.length)), 0, snippet);
  snippets.list = list;
  save();
}

export { payload } from './snippet.js';
