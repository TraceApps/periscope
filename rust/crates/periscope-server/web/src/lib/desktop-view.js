// Where the remote desktop sits in the viewer, and how to map between the
// two, as the app's DesktopView: one model for every input path, so a tap, a
// mouse click and a trackpad cursor agree on which remote pixel they mean.
//
// The desktop is drawn at scale = fitScale * zoom with its top-left corner at
// origin. zoom 1 is "fit": the whole desktop visible, letterboxed.

import { edgePush } from './pointer-edge.js';

export const MAX_ZOOM = 8;

const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));

export class DesktopView {
  constructor(remote = { width: 0, height: 0 }, area = { width: 0, height: 0 }) {
    this.remote = { ...remote };
    this.area = { ...area };
    this.zoom = 1;
    this.origin = { x: 0, y: 0 };
    // Zooming out below fit only goes as far as actual size, the one reason
    // to want it: a small desktop in a large window.
    this.minZoom = 1;
    this.clamp();
  }

  get empty() {
    return !this.remote.width || !this.remote.height || !this.area.width || !this.area.height;
  }

  /** Viewer pixels per remote pixel when fitted. */
  get fitScale() {
    if (this.empty) return 1;
    return Math.min(this.area.width / this.remote.width, this.area.height / this.remote.height);
  }

  get scale() {
    return this.fitScale * this.zoom;
  }

  get isFitted() {
    return Math.abs(this.zoom - 1) < 0.001;
  }

  /** Part of the desktop is off screen: zoomed in past fitted. (Zoomed out,
   *  to Actual Size in a big window, all of it shows.) */
  get overflows() {
    return this.zoom > 1.001;
  }

  /** The desktop's rectangle in viewer coordinates. */
  get rect() {
    const s = this.scale;
    return { x: this.origin.x, y: this.origin.y, width: this.remote.width * s, height: this.remote.height * s };
  }

  /** The part of the desktop on screen, in remote pixels. */
  get visibleRemote() {
    const s = this.scale;
    if (s <= 0 || this.empty) return { x: 0, y: 0, width: 0, height: 0 };
    const x = Math.max(0, -this.origin.x / s), y = Math.max(0, -this.origin.y / s);
    const right = Math.min(this.remote.width, (this.area.width - this.origin.x) / s);
    const bottom = Math.min(this.remote.height, (this.area.height - this.origin.y) / s);
    return { x, y, width: Math.max(0, right - x), height: Math.max(0, bottom - y) };
  }

  /** Moves the view so this remote point is in the middle, within the edges. */
  centerOn(rx, ry) {
    const s = this.scale;
    this.origin = { x: this.area.width / 2 - rx * s, y: this.area.height / 2 - ry * s };
    this.clamp();
  }

  /** The zoom that fills the area edge to edge, cropping the longer side. */
  get coverZoom() {
    const fit = this.fitScale;
    if (fit <= 0 || this.empty) return 1;
    return Math.max(this.area.width / (this.remote.width * fit), this.area.height / (this.remote.height * fit));
  }

  /** Fitting wastes much of the area: a desktop held the other way round
   *  from the screen, such as a wide desktop on an upright phone. */
  get fitWastesArea() {
    if (this.empty) return false;
    const crossed = (this.area.height > this.area.width) !== (this.remote.height > this.remote.width);
    const f = this.fitScale;
    const used = (this.remote.width * f * this.remote.height * f) / (this.area.width * this.area.height);
    return crossed && used < 0.6;
  }

  /** The zoom at which one remote pixel is one physical screen pixel. */
  actualSizeZoom(dpr) {
    const fit = this.fitScale;
    if (fit <= 0 || dpr <= 0) return 1;
    return 1 / (fit * dpr);
  }

  setMinZoom(value) {
    this.minZoom = Math.min(1, value);
    this.zoom = clamp(this.zoom, this.minZoom, MAX_ZOOM);
    this.clamp();
  }

  resize({ remote, area } = {}) {
    if (remote && remote.width > 0 && remote.height > 0) this.remote = { width: remote.width, height: remote.height };
    if (area && area.width > 0 && area.height > 0) this.area = { width: area.width, height: area.height };
    this.clamp();
  }

  /** A viewer position as a remote pixel, inside the desktop. */
  toRemote(x, y) {
    const s = this.scale;
    if (s <= 0) return { x: 0, y: 0 };
    return {
      x: clamp((x - this.origin.x) / s, 0, Math.max(0, this.remote.width - 1)),
      y: clamp((y - this.origin.y) / s, 0, Math.max(0, this.remote.height - 1)),
    };
  }

  toScreen(x, y) {
    const s = this.scale;
    return { x: this.origin.x + x * s, y: this.origin.y + y * s };
  }

  /** Zooms by [factor] keeping what is under the focal point where it is,
   *  which is what makes a pinch feel attached to the fingers. */
  zoomAt(factor, fx, fy) {
    const s = this.scale;
    const ax = (fx - this.origin.x) / s, ay = (fy - this.origin.y) / s;
    this.zoom = clamp(this.zoom * factor, this.minZoom, MAX_ZOOM);
    const n = this.scale;
    this.origin = { x: fx - ax * n, y: fy - ay * n };
    this.clamp();
  }

  setZoom(zoom, fx = this.area.width / 2, fy = this.area.height / 2) {
    this.zoomAt(zoom / this.zoom, fx, fy);
  }

  panBy(dx, dy) {
    this.origin = { x: this.origin.x + dx, y: this.origin.y + dy };
    this.clamp();
  }

  /** Pans the least distance that brings a remote point at least [margin]
   *  viewer pixels inside the edge, to keep a trackpad cursor in view. */
  ensureVisible(rx, ry, margin = 48) {
    const p = this.toScreen(rx, ry);
    const m = Math.min(margin, Math.min(this.area.width, this.area.height) / 4);
    let dx = 0, dy = 0;
    if (p.x < m) dx = m - p.x;
    if (p.x > this.area.width - m) dx = this.area.width - m - p.x;
    if (p.y < m) dy = m - p.y;
    if (p.y > this.area.height - m) dy = this.area.height - m - p.y;
    if (dx || dy) this.panBy(dx, dy);
  }

  /** A mouse at [x], [y] for [dt] seconds: zoomed in, the desktop scrolls
   *  only while the pointer pushes against an edge (pointer-edge.js), so it
   *  moves one to one over what shows. Whether the view moved, which puts
   *  the pointer over another part of the desktop. */
  edgeScroll(x, y, dt) {
    if (!this.overflows) return false;
    const before = this.origin;
    const d = edgePush(x, y, this.area.width, this.area.height, dt);
    this.panBy(d.x, d.y);
    return this.origin.x !== before.x || this.origin.y !== before.y;
  }

  /** A desktop smaller than the area is centered; a larger one may not be
   *  dragged so far that empty space shows beside it. */
  clamp() {
    const s = this.scale;
    const axis = (o, len, content) => (content <= len ? (len - content) / 2 : clamp(o, len - content, 0));
    this.origin = { x: axis(this.origin.x, this.area.width, this.remote.width * s), y: axis(this.origin.y, this.area.height, this.remote.height * s) };
  }
}

/** The app's DesktopMinimap: the whole desktop at most [maxWidth] by
 *  [maxHeight], [k] minimap pixels per remote pixel, and the part on screen
 *  as [box] in minimap pixels. Null when all of it is on screen. */
export function minimap(view, maxWidth = 150, maxHeight = 110) {
  const { width, height } = view.remote;
  if (!width || !height || !view.overflows) return null;
  const k = Math.min(maxWidth / width, maxHeight / height);
  const seen = view.visibleRemote;
  return { width: width * k, height: height * k, k, box: { x: seen.x * k, y: seen.y * k, width: seen.width * k, height: seen.height * k } };
}
