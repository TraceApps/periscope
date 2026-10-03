import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/backup/recovery_key.dart';

void main() {
  test(
    'a recovery key is five groups of five with no look-alike characters',
    () {
      final key = generateRecoveryKey();
      expect(RegExp(r'^([A-Z2-9]{5}-){4}[A-Z2-9]{5}$').hasMatch(key), isTrue);
      expect(key, isNot(matches(RegExp('[01OIL]'))));
    },
  );

  test('keys differ, and a seeded source gives a fixed one', () {
    expect(generateRecoveryKey(), isNot(generateRecoveryKey()));
    expect(generateRecoveryKey(Random(1)), generateRecoveryKey(Random(1)));
  });
}
