// A fingerprint as it's compared by eye against the host, as the app's
// formatFingerprint: a certificate's hex digest in colon pairs (two lines
// for SHA-256), the way openssl prints it; an SSH key's SHA256:<base64> in
// groups of four; anything else as it is.
export function fingerprint(fp) {
  if (!fp) return '';
  if (fp.startsWith('SHA256:')) return `SHA256: ${fp.slice(7).match(/.{1,4}/g)?.join(' ') ?? ''}`;
  if (!/^[0-9a-f:]+$/i.test(fp)) return fp;
  const pairs = fp.replace(/[^0-9a-f]/gi, '').toUpperCase().match(/../g) ?? [];
  return pairs.length <= 16 ? pairs.join(':') : `${pairs.slice(0, 16).join(':')}\n${pairs.slice(16).join(':')}`;
}
