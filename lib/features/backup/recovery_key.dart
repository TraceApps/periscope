import 'dart:math';

/// A new sync passphrase nobody has to invent: 25 characters from an alphabet
/// without the ones that get misread (0/O, 1/I/L), in groups of five, about
/// 125 bits. It is shown once to be kept safe, since nobody can reset it.
String generateRecoveryKey([Random? random]) {
  const alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  final r = random ?? Random.secure();
  final chars = <String>[
    for (var i = 0; i < 25; i++) alphabet[r.nextInt(alphabet.length)],
  ];
  return <String>[
    for (var g = 0; g < 5; g++) chars.sublist(g * 5, g * 5 + 5).join(),
  ].join('-');
}
