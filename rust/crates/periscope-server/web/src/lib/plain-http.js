// Whether signing in at an address sends the password over the open
// internet unencrypted: http:// to anything but this computer or a private
// network. The app's rule, case for case (lib/features/server/plain_http.dart),
// with the same test.
export function sendsInTheClear(address) {
  const a = String(address ?? '').trim();
  if (!a.toLowerCase().startsWith('http://')) return false;
  let host = '';
  try {
    host = new URL(a).hostname.toLowerCase();
  } catch {
    return false;
  }
  if (!host) return false;
  return !privateHost(host.replace(/^\[|\]$/g, ''));
}

function privateHost(host) {
  if (host === 'localhost' || host.endsWith('.localhost')) return true;
  const v4 = host.split('.').map((p) => (/^\d+$/.test(p) ? Number(p) : NaN));
  if (v4.length === 4 && v4.every((p) => p >= 0 && p <= 255)) {
    const [a, b] = v4;
    return a === 10 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168) || a === 127 || (a === 169 && b === 254) || (a === 100 && b >= 64 && b <= 127);
  }
  if (host.includes(':')) {
    return host === '::1' || /^(fc|fd|fe8|fe9|fea|feb)/.test(host);
  }
  // A single name ("nas") is found on the local network.
  if (!host.includes('.')) return true;
  return ['.local', '.lan', '.home', '.home.arpa', '.internal', '.ts.net'].some((s) => host.endsWith(s));
}
