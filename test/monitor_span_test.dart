import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/platform/monitor_span.dart';

void main() {
  LocalMonitor m(
    int x,
    int y,
    int w,
    int h, {
    double scale = 1,
    bool p = false,
  }) => LocalMonitor(x: x, y: y, width: w, height: h, scale: scale, primary: p);

  test('two monitors side by side make one desktop the window covers', () {
    final layout = SpanLayout.of(<LocalMonitor>[
      m(1920, 0, 1920, 1080),
      m(0, 0, 1920, 1080, p: true),
    ], physicalUnits: false)!;
    expect(layout.desktop, (width: 3840, height: 1080));
    expect(layout.window, (x: 0, y: 0, width: 3840, height: 1080));
  });

  test("logical pixels become physical at the monitors' scale", () {
    final layout = SpanLayout.of(<LocalMonitor>[
      m(0, 0, 1280, 720, scale: 2, p: true),
      m(1280, 0, 1280, 720, scale: 2),
    ], physicalUnits: false)!;
    expect(layout.desktop, (width: 5120, height: 1440));
    expect(layout.monitors[1].x, 2560);
    // The window is placed in the desktop's own (logical) units.
    expect(layout.window.width, 2560);
  });

  test("one monitor, or monitors at different scales, don't span", () {
    expect(
      SpanLayout.of(<LocalMonitor>[m(0, 0, 1920, 1080)], physicalUnits: true),
      isNull,
    );
    expect(
      SpanLayout.of(<LocalMonitor>[
        m(0, 0, 1920, 1080),
        m(1920, 0, 2560, 1440, scale: 1.5),
      ], physicalUnits: true),
      isNull,
    );
  });
}
