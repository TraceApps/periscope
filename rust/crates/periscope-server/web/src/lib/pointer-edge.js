// A mouse on a desktop, the same on the web desktop page, in the browser
// viewer and in the app (desktop_view.dart, remote_session_screen.dart,
// MainActivity.kt):
//
// A mouse points wherever it is, whatever Touch Mode is set, and so does a
// touchpad that the browser reports as touch while it hovers (a tablet's
// keyboard cover, Chrome on Android: its moves come as touch with no button
// down, its clicks as a mouse). A pen points directly where it is, touching
// or hovering, whatever Touch Mode is set, as the app's stylus, but isn't
// the mouse: it leaves the trackpad cursor shown and pushes no edge.
//
// Zoomed in, the picture stays still while the pointer moves over it, one
// to one, which is what zooming in is for; it scrolls only when the pointer
// pushes against an edge, faster the deeper into the edge's margin, as
// Microsoft's Remote Desktop does. Applied a frame at a time.
//
// The viewer can't import this: it carries a copy between its pointer-edge
// marks, run through the same cases (tests/pointer-edge.test.mjs, with the
// app's in design/edge-scroll-cases.json).

// <pointer-edge>
/** How far in from each edge a zoomed picture scrolls: 8% of the shorter
 *  side, at least 24 pixels. */
function edgeMargin(width, height) {
  return Math.max(24, 0.08 * Math.min(width, height));
}

/** How far to move a zoomed picture in [dt] seconds with the pointer at
 *  [x], [y] in an area [width] by [height]: toward the edge pushed against,
 *  20 margins a second at the very edge, less the less deep into the margin,
 *  nothing away from the edges. A positive x moves the picture right, to
 *  show more of its left. A frame counts at most 50 ms, so a stall never
 *  makes it jump. */
function edgePush(x, y, width, height, dt) {
  const m = edgeMargin(width, height);
  const depth = (p, len) => {
    const near = Math.max(0, p), far = Math.max(0, len - 1 - p);
    if (near < m) return (m - near) / m;
    if (far < m) return -(m - far) / m;
    return 0;
  };
  const step = 20 * m * Math.min(Math.max(0, dt), 0.05);
  return { x: depth(x, width) * step, y: depth(y, height) * step };
}

/** Whether a pointer event is the mouse's: a mouse, or a "touch" with no
 *  button and no finger down ([fingerDown] says whether this pointer has
 *  one), which is a touchpad hovering. The mouse hides the trackpad cursor
 *  and pushes against the edges. A pen isn't the mouse: it points directly
 *  where it is, touching or hovering, as the app's stylus. */
function pointsAsMouse(e, fingerDown) {
  if (e.pointerType === 'touch') return !e.buttons && !fingerDown;
  return e.pointerType !== 'pen';
}
// </pointer-edge>

export { edgeMargin, edgePush, pointsAsMouse };
