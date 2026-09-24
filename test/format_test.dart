import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/format.dart';

void main() {
  final now = DateTime(2026, 9, 24, 15, 0);
  test('timeAgo', () {
    expect(timeAgo(now.subtract(const Duration(seconds: 10)), now: now), 'just now');
    expect(timeAgo(now.subtract(const Duration(minutes: 5)), now: now), '5m ago');
    expect(timeAgo(now.subtract(const Duration(hours: 3)), now: now), '3h ago');
    expect(timeAgo(DateTime(2026, 9, 23, 9), now: now), 'yesterday');
    expect(timeAgo(DateTime(2026, 9, 20), now: now), '4d ago');
    expect(timeAgo(DateTime(2026, 3, 2), now: now), 'Mar 2');
    expect(timeAgo(DateTime(2025, 12, 31), now: now), 'Dec 31, 2025');
  });
}
