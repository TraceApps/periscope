// The server's API: JSON both ways, the session in its cookie. An error
// carries the server's sentence for a person.
import { t } from './i18n.js';

// Leaving on purpose (Sign Out): a poll's 401 on the way out isn't news.
export const session = { leaving: false };

export async function api(method, path, body) {
  let res;
  try {
    res = await fetch(`/api${path}`, {
      method,
      headers: body === undefined ? {} : { 'Content-Type': 'application/json' },
      body: body === undefined ? undefined : JSON.stringify(body),
      credentials: 'same-origin',
    });
  } catch {
    // The network dropped, or the server went away: a friendly sentence, not
    // the browser's raw "Failed to fetch".
    throw new Error(t('apiUnreachable'));
  }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const error = new Error(data.error || t('serverAnswered', { code: res.status }));
    error.status = res.status;
    error.data = data;
    // Signed out on the server (expired, or ended elsewhere): the page goes
    // back to signing in, rather than offering a Try Again that can't work.
    if (res.status === 401 && !session.leaving) dispatchEvent(new CustomEvent('periscope-signed-out'));
    throw error;
  }
  return data;
}

// A backup's passphrase as the server takes it: X-Backup-Passphrase, base64
// of its UTF-8 (a header can't carry every character a passphrase may have).
export function passphraseHeader(passphrase) {
  const bytes = new TextEncoder().encode(passphrase);
  let text = '';
  for (const b of bytes) text += String.fromCharCode(b);
  return { 'x-backup-passphrase': btoa(text) };
}

// A file as the whole body (a backup to restore), with its progress.
export function sendFile(method, path, file, { headers = {}, onProgress } = {}) {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open(method, `/api${path}`);
    for (const [k, v] of Object.entries(headers)) xhr.setRequestHeader(k, v);
    if (onProgress) xhr.upload.onprogress = (e) => onProgress(e.loaded, e.total);
    xhr.onload = () => {
      let data = {};
      try { data = JSON.parse(xhr.responseText); } catch { /* not JSON */ }
      if (xhr.status >= 200 && xhr.status < 300) return resolve(data);
      const error = new Error(data.error || t('serverAnswered', { code: xhr.status }));
      error.status = xhr.status;
      reject(error);
    };
    xhr.onerror = () => reject(new Error(t('sessionUploadBrokeOff')));
    xhr.send(file);
  });
}

// After a restore the server restarts: waits until it answers again.
export async function whenBack() {
  await new Promise((r) => setTimeout(r, 2500));
  for (let i = 0; i < 90; i++) {
    try {
      const res = await fetch('/api/setup', { cache: 'no-store' });
      if (res.ok) return true;
    } catch { /* still restarting */ }
    await new Promise((r) => setTimeout(r, 1000));
  }
  return false;
}
