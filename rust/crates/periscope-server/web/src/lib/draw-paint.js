// Draw: how a board (draw.js) is painted on a canvas, the same on every
// browser side: Share My Screen's page here, and the browser viewer's copy
// (its <draw-paint> block, held to this by tests/draw-paint.test.mjs). The
// app paints the same way (lib/features/draw).
import { SCALE, HIGHLIGHTER_ALPHA, strokeAlpha, pointAlpha, arrowHead } from './draw.js';

/// Paints [board] as it is at [now] onto the 2D context [g] (already
/// scaled to CSS pixels), the picture shown at [rect] ({left, top, w, h},
/// in the canvas's CSS pixels). Points go across and down the picture;
/// widths are of its height, never under 1.5 px.
export function paintBoard(g, board, now, rect) {
  const X = (v) => rect.left + (v / SCALE) * rect.w;
  const Y = (v) => rect.top + (v / SCALE) * rect.h;
  for (const s of board.strokes) {
    const pts = s.points;
    if (!pts.length) continue;
    const w = Math.max(1.5, (s.width / SCALE) * rect.h);
    g.save();
    g.strokeStyle = s.color;
    g.fillStyle = s.color;
    g.lineWidth = w;
    g.lineCap = 'round';
    g.lineJoin = 'round';
    if (s.tool === 'laser') {
      // The trail: each piece as faded as its newer end; then the head, a
      // dot with a soft halo.
      for (let i = 1; i < pts.length; i++) {
        const a = pointAlpha(s, i, now);
        if (a <= 0) continue;
        g.globalAlpha = a;
        g.beginPath();
        g.moveTo(X(pts[i - 1][0]), Y(pts[i - 1][1]));
        g.lineTo(X(pts[i][0]), Y(pts[i][1]));
        g.stroke();
      }
      const head = pts[pts.length - 1];
      const a = pointAlpha(s, pts.length - 1, now);
      if (a > 0) {
        g.globalAlpha = a * 0.3;
        g.beginPath();
        g.arc(X(head[0]), Y(head[1]), 1.6 * w, 0, Math.PI * 2);
        g.fill();
        g.globalAlpha = a;
        g.beginPath();
        g.arc(X(head[0]), Y(head[1]), 0.9 * w, 0, Math.PI * 2);
        g.fill();
      }
      g.restore();
      continue;
    }
    const alpha = strokeAlpha(board, s, now) * (s.tool === 'highlighter' ? HIGHLIGHTER_ALPHA : 1);
    if (alpha <= 0) { g.restore(); continue; }
    g.globalAlpha = alpha;
    const [x0, y0] = [X(pts[0][0]), Y(pts[0][1])];
    const last = pts[pts.length - 1];
    const [x1, y1] = [X(last[0]), Y(last[1])];
    g.beginPath();
    if (s.tool === 'box') {
      g.rect(Math.min(x0, x1), Math.min(y0, y1), Math.abs(x1 - x0), Math.abs(y1 - y0));
      g.stroke();
    } else if (pts.length === 1 || (s.tool === 'arrow' && x0 === x1 && y0 === y1)) {
      // A single point: a dot as wide as the line.
      g.arc(x0, y0, w / 2, 0, Math.PI * 2);
      g.fill();
    } else if (s.tool === 'arrow') {
      g.moveTo(x0, y0);
      g.lineTo(x1, y1);
      for (const [ax, ay, bx, by] of arrowHead(x0, y0, x1, y1, w)) {
        g.moveTo(ax, ay);
        g.lineTo(bx, by);
      }
      g.stroke();
    } else {
      // Pen and highlighter: one path, so a highlighter's overlaps are no
      // darker than the rest of it.
      g.moveTo(x0, y0);
      for (let i = 1; i < pts.length; i++) g.lineTo(X(pts[i][0]), Y(pts[i][1]));
      g.stroke();
    }
    g.restore();
  }
}
