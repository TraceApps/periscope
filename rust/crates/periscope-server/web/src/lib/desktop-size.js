// The desktop size to ask the computer for, as the app's _desiredDesktop:
// the window in the screen's own pixels (not CSS pixels, which on a dense
// screen are two or three of them, and gave a soft, scaled-up picture),
// with the scale to draw at, so text there is the size it would be here.

/** [cssWidth] x [cssHeight] at [dpr] screen pixels a CSS pixel:
 *  { w, h } in screen pixels (even, 200 to 8192, as the protocol wants)
 *  and { s }, the scale in percent (100 to 500). */
export function desktopSize(cssWidth, cssHeight, dpr = 1) {
  const ratio = Number.isFinite(dpr) && dpr > 0 ? dpr : 1;
  const px = (v) => Math.min(8192, Math.max(200, Math.floor(Math.round(v * ratio) / 2) * 2));
  return { w: px(cssWidth), h: px(cssHeight), s: Math.min(500, Math.max(100, Math.round(ratio * 100))) };
}
