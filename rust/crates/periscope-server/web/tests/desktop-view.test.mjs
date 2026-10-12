// node --test: the desktop's place in the viewer, as the app's
// (test/desktop_view_test.dart), and its minimap (desktop_minimap.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { DesktopView, minimap } from '../src/lib/desktop-view.js';

const near = (a, b, d = 0.5) => assert.ok(Math.abs(a - b) <= d, `${a} is not about ${b}`);

test('a wide desktop on an upright phone, filled: top to bottom, the rest off to the side', () => {
  const v = new DesktopView({ width: 1920, height: 1080 }, { width: 412, height: 800 });
  v.setZoom(v.coverZoom);
  near(v.rect.height, 800);
  near(v.visibleRemote.height, 1080);
  assert.ok(v.visibleRemote.width < 1920);
});

test('centering on a point moves the view there, within the edges', () => {
  const v = new DesktopView({ width: 1920, height: 1080 }, { width: 412, height: 800 });
  v.setZoom(3);
  v.centerOn(960, 540);
  near(v.visibleRemote.x + v.visibleRemote.width / 2, 960, 1);
  v.centerOn(0, 0);
  near(v.visibleRemote.x, 0, 0.01);
  near(v.visibleRemote.y, 0, 0.01);
});

test('fitted, all of it is on screen', () => {
  const v = new DesktopView({ width: 1920, height: 1080 }, { width: 1280, height: 800 });
  assert.deepEqual(v.visibleRemote, { x: 0, y: 0, width: 1920, height: 1080 });
});

test('the minimap: the desktop at most 150 by 110, the part on screen outlined', () => {
  const v = new DesktopView({ width: 1920, height: 1080 }, { width: 1280, height: 720 });
  v.setZoom(2);
  v.centerOn(960, 540);
  const m = minimap(v);
  near(m.width, 150, 0.01);
  near(m.height, 84.375, 0.01);
  // Half the desktop each way, in the middle.
  near(m.box.width, 75, 0.01);
  near(m.box.height, 42.19, 0.01);
  near(m.box.x, 37.5, 0.01);
  assert.equal(minimap(new DesktopView()), null);
});

test('zoomed out to Actual Size, all of it shows: no minimap', () => {
  const v = new DesktopView({ width: 640, height: 400 }, { width: 1280, height: 800 });
  const actual = v.actualSizeZoom(1);
  v.setMinZoom(actual);
  v.setZoom(actual);
  assert.ok(!v.isFitted);
  assert.equal(v.overflows, false);
  assert.equal(minimap(v), null);
  v.setZoom(2);
  assert.equal(v.overflows, true);
});
