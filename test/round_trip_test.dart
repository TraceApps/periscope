import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/widgets/stats_overlay.dart';

// The web console's are the same (web/tests/round-trip.test.mjs).
void main() {
  test('the words', () {
    expect(rttText(null), '–');
    expect(rttText(0), '<1 ms');
    expect(rttText(42), '42 ms');
  });

  test('the grades', () {
    expect(rttLevel(null), isNull);
    expect(rttLevel(30), 'good');
    expect(rttLevel(31), 'fair');
    expect(rttLevel(80), 'fair');
    expect(rttLevel(81), 'poor');
  });
}
