// A small picture of a desktop for its card, as the browser viewer takes a
// computer's (viewer.html sendPicture): 320 pixels wide, a JPEG, never a
// blank frame (nearly every pixel black isn't a screen), kept by the server
// for whoever may open it.

/** [source] (a canvas or video, [width] by [height]) as a small JPEG's
 *  bytes, or null when it's blank or can't be read. */
export function smallPicture(source, width, height) {
  if (!width || !height) return null;
  const canvas = document.createElement('canvas');
  canvas.width = 320;
  canvas.height = Math.max(1, Math.round(320 * height / width));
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

/** Sends [bytes] to [url] (PUT), as the page closes too. */
export function sendPicture(url, bytes) {
  if (!bytes) return;
  fetch(url, { method: 'PUT', body: bytes, credentials: 'same-origin', keepalive: true }).catch(() => {});
}
