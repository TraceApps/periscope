import { t } from './i18n.js';

// A private key chosen from a local file, read into the page (never uploaded
// on its own: it goes to the server only to sign in, as a pasted key does).
// Up to 64 KB, which is far more than any key file needs.
export const KEY_FILE_LIMIT = 64 * 1024;

export async function readKeyFile(file) {
  if (!file) return '';
  if (file.size > KEY_FILE_LIMIT) throw new Error(t('hostEditorKeyFileTooBig'));
  const text = await new Promise((ok, fail) => {
    const reader = new FileReader();
    reader.onload = () => ok(String(reader.result ?? ''));
    reader.onerror = () => fail(new Error(t('hostEditorKeyFileUnreadable')));
    reader.readAsText(file);
  });
  if (text.includes('\0')) throw new Error(t('keyErrorNotPrivate'));
  return text;
}
