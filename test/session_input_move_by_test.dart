import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/input/session_input.dart';

void main() {
  // The sends themselves go to Rust, not loaded here (and caught): what's
  // checked is where the pointer is reckoned to be, which is where it's
  // drawn while the mouse is captured.
  const desktop = Size(1920, 1080);

  test('a captured mouse moves the pointer by as much, within the desktop', () {
    for (final input in <SessionInput>[SessionInput.vnc(1), SessionInput.rdp(2)]) {
      input.moveTo(const Offset(100, 100));
      input.moveBy(25.5, -40, desktop);
      expect(input.position, const Offset(125.5, 60));
      input.moveBy(-500, 5000, desktop);
      expect(input.position, const Offset(0, 1079));
      input.moveBy(99999, -99999, desktop);
      expect(input.position, const Offset(1919, 0));
    }
  });

  test('watching only, the place still follows (nothing is sent)', () {
    final input = SessionInput.rdp(3)..viewOnly = true;
    input.moveBy(10, 10, desktop);
    expect(input.position, const Offset(10, 10));
  });
}
