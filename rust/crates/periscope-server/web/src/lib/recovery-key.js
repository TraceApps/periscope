// A strong passphrase nobody has to invent, as the app's recovery_key.dart
// makes one: 25 characters from an alphabet without the ones that get misread
// (0/O, 1/I/L), in groups of five, about 125 bits.
const ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

export function generateKey(random = (n) => {
  // Uniform: values past the last whole multiple of n are drawn again.
  const limit = Math.floor(256 / n) * n;
  const one = new Uint8Array(1);
  for (;;) {
    crypto.getRandomValues(one);
    if (one[0] < limit) return one[0] % n;
  }
}) {
  const chars = Array.from({ length: 25 }, () => ALPHABET[random(ALPHABET.length)]);
  return [0, 1, 2, 3, 4].map((g) => chars.slice(g * 5, g * 5 + 5).join('')).join('-');
}

// The shortest passphrase a downloaded backup may be locked with (the server
// and the app ask for the same).
export const MIN_BACKUP_PASSPHRASE = 12;
