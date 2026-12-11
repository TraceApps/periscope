// Draw: what every side works out the same way, once. Strokes are sent as
// they're drawn, about every 33 ms ("D" and JSON on the input channel),
// with points as whole numbers from 0 to 10000 across and down the shown
// picture; each person has a color of six; a laser's trail fades in under
// a second, and every other stroke 4 s after it ends unless Keep is on. The
// browser viewer carries a copy (its <draw-logic> block), the app
// lib/features/session/draw/draw_logic.dart, and the agent
// src/stage/draw.rs; all are held to design/draw-cases.json by their tests.

/// Points and widths are sent as fractions of the shown picture, times this.
export const SCALE = 10000;
/// How often a stroke being drawn is sent.
export const BATCH_MS = 33;
/// How long a laser's point stays (its trail).
export const LASER_TRAIL_MS = 700;
/// How long a finished stroke stays before it fades, unless Keep is on.
export const FADE_AFTER_MS = 4000;
/// How long it takes to fade.
export const FADE_MS = 600;
/// The six colors, one per person: the design's people colors.
export const PALETTE = ['#e2b451', '#5fb4ff', '#f06a7e', '#3dd9a4', '#c58bff', '#ff9a52'];
/// The tools, by the names sent.
export const TOOLS = ['laser', 'pen', 'highlighter', 'arrow', 'box'];
/// Each tool's width, in 1/10000 of the shown picture's height.
export const WIDTHS = { laser: 60, pen: 40, highlighter: 180, arrow: 40, box: 40 };
/// How see-through a highlighter is.
export const HIGHLIGHTER_ALPHA = 0.35;
/// An arrow's head: each side this many widths long, this far (radians)
/// off the line.
export const ARROW_HEAD = 5;
export const ARROW_ANGLE = 0.5;

/// Whether a tool's stroke is its two ends (an arrow, a box), sent whole
/// each time, rather than its points, sent as they come.
export function isShape(tool) {
  return tool === 'arrow' || tool === 'box';
}

/// A fraction of the picture as sent: a whole number from 0 to 10000.
export function quantize(f) {
  if (!Number.isFinite(f)) return 0;
  return Math.min(SCALE, Math.max(0, Math.round(f * SCALE)));
}

/// A person's own color, the same wherever they are: by their name.
export function colorFor(name) {
  const bytes = new TextEncoder().encode(String(name ?? '').trim().toLowerCase());
  let h = 0x811c9dc5;
  for (const b of bytes) {
    h ^= b;
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return PALETTE[h % PALETTE.length];
}

/// A stroke being drawn here.
/// Who's drawing, for "{name} is drawing": the person without their
/// device ("Sam", not "Sam (Chrome on Linux)"), as the agent's pill and the
/// app's say it.
export function drawerName(by) {
  return String(by ?? '').split(' (')[0].trim();
}

export function startStroke(id, tool, color, width = WIDTHS[tool]) {
  return { id, tool, color, width, queue: [], first: null, last: null, changed: false, ended: false, endSent: false };
}

/// A point of it, as fractions of the picture.
export function addPoint(st, x, y) {
  const q = [quantize(x), quantize(y)];
  if (isShape(st.tool)) {
    if (!st.first) st.first = q;
    if (!st.last || st.last[0] !== q[0] || st.last[1] !== q[1]) {
      st.last = q;
      st.changed = true;
    }
    return;
  }
  if (st.last && st.last[0] === q[0] && st.last[1] === q[1]) return;
  st.queue.push(q);
  st.last = q;
}

/// The stroke is done (the button or finger is up).
export function endStroke(st) {
  st.ended = true;
}

/// What to send now: the points since the last time (an arrow or box:
/// both its ends), with "e" once it's done; null when there's nothing new.
export function takeBatch(st) {
  if (st.endSent) return null;
  let p;
  if (isShape(st.tool)) {
    if (!st.first || (!st.changed && !st.ended)) return null;
    p = [...st.first, ...(st.last ?? st.first)];
    st.changed = false;
  } else {
    if (st.queue.length === 0 && !st.ended) return null;
    p = st.queue.flat();
    st.queue = [];
  }
  const msg = { s: st.id, t: st.tool, c: st.color, w: st.width, p };
  if (st.ended) {
    msg.e = 1;
    st.endSent = true;
  }
  return msg;
}

/// Whether a stroke being drawn is due to be sent again.
export function batchDue(lastAt, now) {
  return now - lastAt >= BATCH_MS;
}

/// The strokes shown: everyone's, in the order they began.
export function newBoard() {
  return { strokes: [], keep: {} };
}

function validColor(c) {
  return typeof c === 'string' && /^#[0-9a-fA-F]{6}$/.test(c) ? c.toLowerCase() : PALETTE[0];
}

/// A "D" message from [from] (a viewer; "me" for this side's own) at [now]
/// (ms) onto the board.
export function applyDraw(board, msg, from, now) {
  if (!msg || typeof msg !== 'object') return;
  if (msg.clear) {
    board.strokes = board.strokes.filter((s) => s.from !== from);
    return;
  }
  if (msg.undo != null) {
    board.strokes = board.strokes.filter((s) => !(s.from === from && s.id === msg.undo));
    return;
  }
  if (typeof msg.keep === 'boolean' || msg.keep === 0 || msg.keep === 1) {
    const on = Boolean(msg.keep);
    board.keep[from] = on;
    // Off: what was kept has its 4 s from now.
    if (!on) for (const s of board.strokes) if (s.from === from && s.end != null) s.end = now;
    return;
  }
  if (typeof msg.s !== 'number' || !TOOLS.includes(msg.t)) return;
  let s = board.strokes.find((x) => x.from === from && x.id === msg.s);
  if (!s) {
    s = { from, id: msg.s, tool: msg.t, color: validColor(msg.c), width: Math.min(1000, Math.max(1, Number(msg.w) || WIDTHS[msg.t])), points: [], end: null };
    board.strokes.push(s);
  }
  if (s.end != null) return;
  const p = Array.isArray(msg.p) ? msg.p : [];
  const pts = [];
  for (let i = 0; i + 1 < p.length; i += 2) {
    const x = Number(p[i]);
    const y = Number(p[i + 1]);
    if (Number.isFinite(x) && Number.isFinite(y)) pts.push([Math.min(SCALE, Math.max(0, x)), Math.min(SCALE, Math.max(0, y)), now]);
  }
  if (isShape(s.tool)) {
    if (pts.length) s.points = [pts[0], pts[pts.length - 1]];
  } else {
    s.points.push(...pts);
  }
  if (msg.e) s.end = now;
}

/// Everything [from] drew goes (they left).
export function clearFrom(board, from) {
  board.strokes = board.strokes.filter((s) => s.from !== from);
}

/// How see-through a whole stroke is now, from 1 (as drawn) to 0 (gone):
/// a laser's is its head's (each of its points: pointAlpha).
export function strokeAlpha(board, s, now) {
  if (s.tool === 'laser') {
    if (s.end == null) return 1;
    return Math.max(0, 1 - (now - s.end) / LASER_TRAIL_MS);
  }
  if (s.end == null || board.keep[s.from]) return 1;
  const t = now - s.end;
  if (t < FADE_AFTER_MS) return 1;
  return Math.max(0, 1 - (t - FADE_AFTER_MS) / FADE_MS);
}

/// A laser point's, drawn at [at]: its trail fades in under a second; the
/// last point (the head) stays while the laser is held.
export function pointAlpha(s, index, now) {
  const head = index === s.points.length - 1;
  if (head && s.end == null) return 1;
  const since = head ? Math.max(s.points[index][2], s.end ?? 0) : s.points[index][2];
  return Math.max(0, Math.min(1, 1 - (now - since) / LASER_TRAIL_MS));
}

/// The strokes still to show at [now], dropping those gone (and a laser's
/// points that have faded, all but its head).
export function prune(board, now) {
  board.strokes = board.strokes.filter((s) => strokeAlpha(board, s, now) > 0);
  for (const s of board.strokes) {
    if (s.tool !== 'laser') continue;
    let drop = 0;
    while (drop < s.points.length - 1 && pointAlpha(s, drop, now) <= 0) drop++;
    if (drop) s.points.splice(0, drop);
  }
  return board.strokes;
}

/// Whether anything on the board still changes by itself (a laser's trail,
/// a fade), so it has to be drawn again soon.
export function animating(board, now) {
  return board.strokes.some((s) => s.tool === 'laser' ? s.points.length > 1 || s.end != null : s.end != null && !board.keep[s.from] && now - s.end >= FADE_AFTER_MS - BATCH_MS);
}

/// When the board next changes by itself (ms), or null: what a side that
/// sleeps between frames waits for.
export function nextChange(board, now) {
  let at = null;
  const take = (t) => {
    if (at == null || t < at) at = t;
  };
  for (const s of board.strokes) {
    if (s.tool === 'laser') {
      if (s.points.length > 1 || s.end != null) take(now);
    } else if (s.end != null && !board.keep[s.from]) {
      take(Math.max(now, s.end + FADE_AFTER_MS));
    }
  }
  return at;
}

/// An arrow's two head lines, from its tip back ([x0],[y0] its tail; [w]
/// its width; all in one unit): [[x, y, x, y], [x, y, x, y]].
export function arrowHead(x0, y0, x1, y1, w) {
  const len = ARROW_HEAD * w;
  const a = Math.atan2(y1 - y0, x1 - x0);
  const side = (d) => [x1, y1, x1 - len * Math.cos(a + d), y1 - len * Math.sin(a + d)];
  return [side(ARROW_ANGLE), side(-ARROW_ANGLE)];
}
