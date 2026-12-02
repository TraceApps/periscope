// The desktop size to ask the computer for, as the app's _desiredDesktop:
// the window in the screen's own pixels (not CSS pixels, which on a dense
// screen are two or three of them, and gave a soft, scaled-up picture),
// with the scale to draw at, so text there is the size it would be here.

/** The most the server runs on one side (screen.rs window_size). */
export const MOST = 3840;

/** [cssWidth] x [cssHeight] at [dpr] screen pixels a CSS pixel:
 *  { w, h } in screen pixels (even, 200 at least) and { s }, the scale in
 *  percent (100 to 500). A window with more than [most] screen pixels on a
 *  side is asked for smaller, both sides and the scale together, so the
 *  desktop keeps the window's shape and its text its size (a 5K screen at
 *  2x gets 3840 wide at 150%, not a 3840 square cut off one side). */
export function desktopSize(cssWidth, cssHeight, dpr = 1, most = MOST) {
  let ratio = Number.isFinite(dpr) && dpr > 0 ? dpr : 1;
  const longest = Math.max(cssWidth, cssHeight, 1);
  if (longest * ratio > most) ratio = most / longest;
  const px = (v) => Math.min(most, Math.max(200, Math.floor(Math.round(v * ratio) / 2) * 2));
  return { w: px(cssWidth), h: px(cssHeight), s: Math.min(500, Math.max(100, Math.round(ratio * 100))) };
}
