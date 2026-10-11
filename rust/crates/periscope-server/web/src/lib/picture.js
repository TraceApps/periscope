// A small picture of a desktop for its card, as the browser viewer takes a
// computer's (viewer.html sendPicture) and the app its own (pngFromRgba):
// within 320 by 200 pixels, a JPEG, never a
// blank frame (nearly every pixel black isn't a screen), kept by the server
// for whoever may open it.

/** [source] (a canvas or video, [width] by [height]) as a small JPEG's
 *  bytes, or null when it's blank or can't be read. */
export function smallPicture(source, width, height) {
  if (!width || !height) return null;
  const canvas = document.createElement('canvas');
  const { w, h } = pictureSize(width, height);
  canvas.width = w;
  canvas.height = h;
  try {
    const g = canvas.getContext('2d');
    g.drawImage(source, 0, 0, canvas.width, canvas.height);
    const px = g.getImageData(0, 0, canvas.width, canvas.height).data;
    let lit = 0;
    for (let i = 0; i < px.length; i += 4) if (px[i] + px[i + 1] + px[i + 2] > 24) lit++;
    if (lit < px.length / 4 * 0.005) return null;
    const jpeg = atob(canvas.toDataURL('image/jpeg', 0.6).split(',')[1]);
    const bytes = new Uint8Array(jpeg.length);
    for (let i = 0; i < jpeg.length; i++) bytes[i] = jpeg.charCodeAt(i);
    return bytes;
  } catch {
    return null;
  }
}

/** The size a [width] by [height] screen's picture is made at: within 320
 *  by 200 (a tall or stacked screen held to the height), as the app's. */
export function pictureSize(width, height) {
  const w = Math.max(1, Math.min(320, Math.floor(200 * width / height)));
  return { w, h: Math.max(1, Math.round(w * height / width)) };
}

/** Sends [bytes] to [url] (PUT), as the page closes too (where it's small
 *  enough: a browser carries no more than 64 KB past a page's closing). */
export function sendPicture(url, bytes) {
  if (!bytes) return;
  fetch(url, { method: 'PUT', body: bytes, credentials: 'same-origin', keepalive: bytes.length < 60000 }).catch(() => {});
}

/** [file] (an image someone picked) as a 256-pixel square JPEG's bytes,
 *  cut from its middle, for their photo; the app makes the same. Its
 *  metadata (where a phone took it) doesn't come along: only the pixels. */
export async function squarePhoto(file) {
  const bitmap = await createImageBitmap(file);
  const side = Math.min(bitmap.width, bitmap.height);
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 256;
  const g = canvas.getContext('2d');
  g.imageSmoothingQuality = 'high';
  g.drawImage(bitmap, (bitmap.width - side) / 2, (bitmap.height - side) / 2, side, side, 0, 0, 256, 256);
  bitmap.close?.();
  const blob = await new Promise((done) => canvas.toBlob(done, 'image/jpeg', 0.88));
  if (!blob) throw new Error('unreadable');
  return new Uint8Array(await blob.arrayBuffer());
}
