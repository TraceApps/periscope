// Turns touch pointers into remote mouse actions, as the app's
// TouchInterpreter does, gesture for gesture.
//
// In both modes:
// * tap: left click (a quick second tap near the first is snapped onto it, so
//   the remote sees a double-click rather than two nearby clicks)
// * long press, then lift: right click
// * two-finger tap: right click
// * two-finger drag: scroll (or pan, when the owner decides so)
// * pinch: zoom
// * three-finger tap: the keyboard
//
// Direct: the finger is the pointer; one-finger drag is a left-button drag;
// long press then slide moves the pointer without a button, for hover.
// Trackpad: one-finger drag moves the cursor; tap then press and drag, or long
// press then slide, is a left-button drag.
//
// actions: pointerAt(x, y), pointerBy(dx, dy), press(button), release(button),
// click(button, at?), twoFingerDrag(dx, dy), pinch(scale, fx, fy, dfx, dfy),
// longPressArmed(), threeFingerTap(). Buttons: 0 left, 1 middle, 2 right.
// Positions are in the viewer's own pixels.

export const TAP_SLOP = 12;
export const LONG_PRESS_MS = 450;
const MULTI_TAP_MS = 300;
const DOUBLE_TAP_MS = 350;
const DOUBLE_TAP_SNAP = 28;
const DRAG_DELAY_MS = 100;
// How far into a scroll the fingers' spread must have changed, relative to
// where it started, for the gesture to be taken as a pinch after all.
const LATE_PINCH_SPREAD = 0.3;

const dist = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);

export class TouchInterpreter {
  constructor(actions, mode = 'direct') {
    this.actions = actions;
    this.mode = mode;
    this.now = () => Date.now();
    this.touches = new Map();
    this.phase = 'idle';
    this.longPress = null;
    this.leftHeld = false;
    this.lastTapAt = null;
    this.lastTapPos = null;
    this.afterTap = false;
    this.multiStart = 0;
    this.maxFingers = 0;
    this.lastCentroid = { x: 0, y: 0 };
    this.lastSpan = 0;
    this.startCentroid = { x: 0, y: 0 };
    this.startSpan = 0;
  }

  get busy() {
    return this.touches.size > 0;
  }

  down(id, x, y) {
    const t = this.now();
    this.touches.set(id, { start: { x, y }, last: { x, y }, at: t, moved: false });
    this.maxFingers = Math.max(this.maxFingers, this.touches.size);
    if (this.touches.size === 1) {
      this.maxFingers = 1;
      this.phase = 'pending';
      this.afterTap = this.lastTapAt != null && t - this.lastTapAt < DOUBLE_TAP_MS;
      this.longPress = setTimeout(() => this.onLongPress(), LONG_PRESS_MS);
      return;
    }
    // Another finger joined.
    this.cancelLongPress();
    switch (this.phase) {
      case 'pending':
        this.phase = 'multi';
        this.multiStart = t;
        break;
      case 'dragging':
        if (!this.leftHeld) {
          // Only a trackpad cursor move so far, and fingers seldom land
          // together: most likely the start of a pinch or scroll.
          this.phase = 'multi';
          this.multiStart = t;
          break;
        }
      // falls through
      case 'armed':
      case 'armedDrag':
      case 'scrolling':
      case 'pinching':
        // A finger landing mid-gesture should not turn it into another one.
        this.releaseLeft();
        this.phase = 'ignoring';
        break;
      default:
        break;
    }
    this.startCentroid = this.lastCentroid = this.centroid();
    this.startSpan = this.lastSpan = this.span();
  }

  move(id, x, y) {
    const touch = this.touches.get(id);
    if (!touch) return;
    const previous = touch.last;
    touch.last = { x, y };
    touch.moved = touch.moved || dist(touch.last, touch.start) > TAP_SLOP;
    const a = this.actions;
    switch (this.phase) {
      case 'pending':
        if (!touch.moved) return;
        this.cancelLongPress();
        // A direct drag presses the button, which cannot be taken back, so a
        // second finger gets a moment to arrive and make this a pinch.
        if (this.mode === 'direct' && this.now() - touch.at < DRAG_DELAY_MS) return;
        this.phase = 'dragging';
        if (this.mode === 'direct') {
          a.pointerAt(touch.start.x, touch.start.y);
          this.pressLeft();
          a.pointerAt(x, y);
        } else {
          if (this.afterTap) this.pressLeft();
          a.pointerBy(x - touch.start.x, y - touch.start.y);
        }
        break;
      case 'dragging':
      case 'armedDrag':
        if (this.mode === 'direct') a.pointerAt(x, y);
        else a.pointerBy(x - previous.x, y - previous.y);
        break;
      case 'armed':
        if (!touch.moved) return;
        this.phase = 'armedDrag';
        if (this.mode === 'direct') a.pointerAt(x, y);
        else {
          this.pressLeft();
          a.pointerBy(x - touch.start.x, y - touch.start.y);
        }
        break;
      case 'multi':
        this.multiMove(true);
        break;
      case 'scrolling':
      case 'pinching':
        this.multiMove(false);
        break;
      default:
        break;
    }
  }

  multiMove(undecided) {
    if (this.touches.size < 2) return;
    const centroid = this.centroid();
    const span = this.span();
    const spread = Math.abs(span - this.startSpan);
    if (undecided) {
      if (this.maxFingers >= 3) return;
      const travel = dist(centroid, this.startCentroid);
      if (spread <= TAP_SLOP && travel <= TAP_SLOP) return;
      // Whichever the fingers are doing more of: the midpoint of two
      // pinching fingers drifts long before their spread changes much.
      this.phase = spread >= travel * 0.5 ? 'pinching' : 'scrolling';
      // Deliver the movement that decided it, so nothing is lost.
      this.lastCentroid = this.startCentroid;
      this.lastSpan = this.startSpan;
    } else if (this.phase === 'scrolling' && this.startSpan > 0 && Math.abs(span / this.startSpan - 1) > LATE_PINCH_SPREAD && spread > TAP_SLOP * 3) {
      // Began as a scroll, but the fingers have since clearly spread or
      // closed: a pinch that started with a slide.
      this.phase = 'pinching';
    }
    if (this.phase === 'pinching') {
      const scale = this.lastSpan <= 0 ? 1 : span / this.lastSpan;
      this.actions.pinch(scale, centroid.x, centroid.y, centroid.x - this.lastCentroid.x, centroid.y - this.lastCentroid.y);
    } else {
      this.actions.twoFingerDrag(centroid.x - this.lastCentroid.x, centroid.y - this.lastCentroid.y);
    }
    this.lastCentroid = centroid;
    this.lastSpan = span;
  }

  up(id) {
    this.lift(id, false);
  }

  cancel(id) {
    this.lift(id, true);
  }

  lift(id, canceled) {
    const touch = this.touches.get(id);
    if (!touch) return;
    this.touches.delete(id);
    const a = this.actions;
    if (canceled) {
      this.cancelLongPress();
      this.releaseLeft();
      this.phase = this.touches.size ? 'ignoring' : 'idle';
      return;
    }
    switch (this.phase) {
      case 'pending':
        this.cancelLongPress();
        if (!touch.moved) this.tap(touch.start);
        else if (this.mode === 'direct') {
          // A flick too quick to have started a drag still was one.
          a.pointerAt(touch.start.x, touch.start.y);
          a.press(0);
          a.pointerAt(touch.last.x, touch.last.y);
          a.release(0);
        }
        break;
      case 'dragging':
      case 'armedDrag':
        this.releaseLeft();
        break;
      case 'armed':
        if (this.mode === 'direct') a.click(2, touch.start);
        else a.click(2);
        break;
      case 'multi':
        if (this.touches.size) return; // A two-finger tap is judged when all are up.
        {
          const quick = this.now() - this.multiStart < MULTI_TAP_MS * 2;
          if (quick && this.maxFingers === 2) {
            if (this.mode === 'direct') a.click(2, this.startCentroid);
            else a.click(2);
          } else if (quick && this.maxFingers === 3) a.threeFingerTap();
        }
        break;
      case 'scrolling':
      case 'pinching':
        if (this.touches.size) {
          // Lifting one of two fingers ends the gesture; the last finger must
          // not suddenly start dragging the pointer.
          this.phase = 'ignoring';
          return;
        }
        break;
      default:
        break;
    }
    if (!this.touches.size) this.phase = 'idle';
  }

  tap(at) {
    const t = this.now();
    const second = this.lastTapAt != null && this.lastTapPos != null && t - this.lastTapAt < DOUBLE_TAP_MS && dist(at, this.lastTapPos) < DOUBLE_TAP_SNAP;
    const target = second && this.mode === 'direct' ? this.lastTapPos : at;
    if (this.mode === 'direct') this.actions.click(0, target);
    else this.actions.click(0);
    // A third tap should not snap onto the second; a double-click is two.
    this.lastTapAt = second ? null : t;
    this.lastTapPos = second ? null : target;
  }

  onLongPress() {
    this.longPress = null;
    if (this.phase !== 'pending') return;
    this.phase = 'armed';
    this.actions.longPressArmed();
  }

  pressLeft() {
    if (this.leftHeld) return;
    this.leftHeld = true;
    this.actions.press(0);
  }

  releaseLeft() {
    if (!this.leftHeld) return;
    this.leftHeld = false;
    this.actions.release(0);
  }

  cancelLongPress() {
    clearTimeout(this.longPress);
    this.longPress = null;
  }

  centroid() {
    if (!this.touches.size) return { x: 0, y: 0 };
    let x = 0, y = 0;
    for (const t of this.touches.values()) { x += t.last.x; y += t.last.y; }
    return { x: x / this.touches.size, y: y / this.touches.size };
  }

  span() {
    if (this.touches.size < 2) return 0;
    const c = this.centroid();
    let total = 0;
    for (const t of this.touches.values()) total += dist(t.last, c);
    return total / this.touches.size;
  }

  dispose() {
    this.cancelLongPress();
    this.touches.clear();
    this.phase = 'idle';
  }
}
