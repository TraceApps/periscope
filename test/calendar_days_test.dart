import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/format.dart';

void main() {
  test('days are counted on dates, so a short or long day is still one', () {
    // Late one evening to early the next morning: a day apart, however many
    // hours that night had (23 on a spring-forward night, 25 in the fall).
    expect(
      calendarDays(DateTime(2026, 3, 7, 23, 30), DateTime(2026, 3, 8, 0, 30)),
      1,
    );
    expect(
      calendarDays(DateTime(2026, 10, 31, 23, 59), DateTime(2026, 11, 1, 0, 1)),
      1,
    );
    expect(
      calendarDays(DateTime(2026, 3, 8, 0, 1), DateTime(2026, 3, 8, 23, 59)),
      0,
    );
    expect(calendarDays(DateTime(2026, 2, 27), DateTime(2026, 3, 2)), 3);
  });
}
