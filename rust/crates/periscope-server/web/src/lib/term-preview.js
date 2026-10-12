// A saved host's last terminal screen, for its card: the app's
// terminalSnapshot (ssh_screen.dart) and _TerminalPreview (host_card.dart),
// rule for rule. Kept in this browser, as the app keeps its own.

const KEY = (id) => `periscope-term-preview:${id}`;

/** The screen's lines (top to bottom) as the card keeps them: right-trimmed,
 *  trailing blank lines dropped, the last [max] of them; null when blank. */
export function snapshot(lines, max = 14) {
  const out = lines.map((l) => l.replace(/\s+$/, ''));
  while (out.length && !out[out.length - 1]) out.pop();
  if (!out.length) return null;
  return out.slice(Math.max(0, out.length - max)).join('\n');
}

/** A shell prompt, split to color it: "user@host", ":~/dir$", the rest. */
const PROMPT = /^(\S*?[\w.-]+@[\w.-]+)(:[^$#%>]*[$#%>])(.*)$/;
export function promptParts(line) {
  const m = PROMPT.exec(line);
  return m ? { who: m[1], where: m[2], rest: m[3] } : null;
}

export function savePreview(id, text) {
  try { localStorage.setItem(KEY(id), text); } catch { /* private window */ }
}

export function loadPreview(id) {
  try { return localStorage.getItem(KEY(id)); } catch { return null; }
}
