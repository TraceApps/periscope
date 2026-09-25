import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/diagnostics.dart';

void main() {
  final d = Diagnostics.instance;
  tearDown(() {
    d
      ..enabled = false
      ..clear();
  });

  test('records nothing while off', () {
    d.add('app', 'hello');
    expect(d.isEmpty, isTrue);
  });

  test('keeps the newest 3000 lines', () {
    d.enabled = true;
    for (var i = 0; i < 3005; i++) {
      d.add('rust', 'line $i');
    }
    expect(d.length, 3000);
    final report = d.report(<String, Object?>{'App version': '1.0.0'});
    expect(report, contains('App version: 1.0.0'));
    expect(report, isNot(contains('line 4\n')));
    expect(report, contains('line 3004'));
  });
}
