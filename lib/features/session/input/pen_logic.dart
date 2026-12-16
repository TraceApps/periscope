import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import '../../../l10n/l10n.dart';

/// A pen as a pen at the computer (the agent's "i" lines, About.pen), as
/// the browser viewer's `<pen-logic>` block (design/pen-cases.json,
/// test/pen_logic_test.dart, web/tests/pen.test.mjs): a sample's line, a
/// frame's samples thinned to what's worth sending, and More's Pen
/// Pressure row.
const int penInRange = 1, penContact = 2, penBarrel = 4, penEraser = 8;

/// The most samples of a stroke sent in a frame (about 960 a second).
const int penMost = 16;

/// One pen sample: where (fractions of the picture), its pressure (0 to
/// 1), its tilt and turn (degrees), and what's held.
class PenSample {
  const PenSample({
    required this.x,
    required this.y,
    this.pressure = 0,
    this.tiltX = 0,
    this.tiltY = 0,
    this.twist = 0,
    this.inRange = true,
    this.contact = false,
    this.barrel = false,
    this.eraser = false,
  });

  final double x, y, pressure, tiltX, tiltY, twist;
  final bool inRange, contact, barrel, eraser;

  factory PenSample.fromJson(Map<String, dynamic> j) => PenSample(
    x: (j['x'] as num? ?? 0).toDouble(),
    y: (j['y'] as num? ?? 0).toDouble(),
    pressure: (j['pressure'] as num? ?? 0).toDouble(),
    tiltX: (j['tiltX'] as num? ?? 0).toDouble(),
    tiltY: (j['tiltY'] as num? ?? 0).toDouble(),
    twist: (j['twist'] as num? ?? 0).toDouble(),
    inRange: j['inRange'] as bool? ?? false,
    contact: j['contact'] as bool? ?? false,
    barrel: j['barrel'] as bool? ?? false,
    eraser: j['eraser'] as bool? ?? false,
  );

  Map<String, Object> toJson() => {
    'x': x,
    'y': y,
    'pressure': pressure,
    'tiltX': tiltX,
    'tiltY': tiltY,
    'twist': twist,
    'inRange': inRange,
    'contact': contact,
    'barrel': barrel,
    'eraser': eraser,
  };
}

/// Halves away from zero, the same on every side.
int _round(double v) => v.isFinite ? (v.sign * v.abs().roundToDouble()).toInt() : 0;

String _fixed(double v) =>
    (_round((v.isFinite ? v : 0).clamp(0.0, 1.0) * 100000) / 100000).toStringAsFixed(5);

int penFlags(PenSample s) {
  if (!s.inRange && !s.contact) return 0;
  return penInRange |
      (s.contact ? penContact : 0) |
      (s.barrel ? penBarrel : 0) |
      (s.eraser ? penEraser : 0);
}

String penLine(PenSample s) {
  final f = penFlags(s);
  int angle(double v) => _round(v).clamp(-90, 90);
  final p = f & penContact != 0 ? _round(s.pressure * 1024).clamp(1, 1024) : 0;
  final twist = ((_round(s.twist) % 360) + 360) % 360;
  return 'i ${_fixed(s.x)} ${_fixed(s.y)} $p ${f != 0 ? angle(s.tiltX) : 0} '
      '${f != 0 ? angle(s.tiltY) : 0} ${f != 0 ? twist : 0} $f';
}

/// A frame's samples, in order, as the lines to send: every change of
/// what's held (touching, a button, the eraser) kept; a stroke's points
/// kept up to [most], evenly, first and last among them; hovering, only
/// where it ended up.
List<String> penBatch(List<PenSample> samples, {int most = penMost}) {
  final out = <String>[];
  var i = 0;
  while (i < samples.length) {
    final f = penFlags(samples[i]);
    var j = i;
    while (j + 1 < samples.length && penFlags(samples[j + 1]) == f) {
      j++;
    }
    final run = samples.sublist(i, j + 1);
    if (f & penContact == 0) {
      out.add(penLine(run.last));
    } else if (run.length <= most) {
      out.addAll(run.map(penLine));
    } else {
      for (var k = 0; k < most; k++) {
        out.add(penLine(run[(k * (run.length - 1) / (most - 1)).round()]));
      }
    }
    i = j + 1;
  }
  return out;
}

/// More's Pen Pressure row, shown once a pen has been used in this
/// session.
class PenMenu {
  const PenMenu(this.show, this.enabled, this.why);
  final bool show, enabled;

  /// 'update' (the agent's too old), or the agent's why: 'uinput',
  /// 'windows', 'other'.
  final String? why;

  @override
  bool operator ==(Object other) =>
      other is PenMenu && other.show == show && other.enabled == enabled && other.why == why;

  @override
  int get hashCode => Object.hash(show, enabled, why);

  @override
  String toString() => 'PenMenu($show, $enabled, $why)';
}

PenMenu penMenu({
  required bool agent,
  bool phone = false,
  required bool seen,
  bool? pen,
  String? why,
}) {
  if (!agent || phone || !seen) return const PenMenu(false, false, null);
  if (pen == true) return const PenMenu(true, true, null);
  if (pen == false) {
    return PenMenu(true, false, const ['uinput', 'windows'].contains(why) ? why : 'other');
  }
  return const PenMenu(true, false, 'update');
}

/// Whether a pointer of [kind] is a pen (either end), which goes as a pen
/// rather than the mouse or a finger.
bool penKind(PointerDeviceKind kind) =>
    kind == PointerDeviceKind.stylus || kind == PointerDeviceKind.invertedStylus;

/// Whether a pointer of [kind] is a pen's eraser end.
bool eraserKind(PointerDeviceKind kind) => kind == PointerDeviceKind.invertedStylus;

/// A Flutter stylus pointer as a sample at [x], [y] (fractions of the
/// picture): its pressure within the device's own range (a pen without
/// pressure presses halfway, as a browser's), its tilt from upright
/// ([tilt], radians) toward [orientation] (radians, 0 up the screen,
/// clockwise) as tilt across and down, its barrel button (the primary
/// stylus button), and the eraser end (an inverted stylus).
PenSample penFromPointer({
  required double x,
  required double y,
  required bool inverted,
  required bool down,
  required int buttons,
  required double pressure,
  required double pressureMin,
  required double pressureMax,
  required double tilt,
  required double orientation,
  bool inRange = true,
}) {
  final p = pressureMax > pressureMin
      ? ((pressure - pressureMin) / (pressureMax - pressureMin)).clamp(0.0, 1.0)
      : (down ? 0.5 : 0.0);
  double deg(double r) => r * 180 / math.pi;
  final t = math.tan(tilt.clamp(0.0, math.pi / 2 - 1e-9));
  return PenSample(
    x: x,
    y: y,
    pressure: p.toDouble(),
    tiltX: deg(math.atan(math.sin(orientation) * t)),
    tiltY: deg(math.atan(-math.cos(orientation) * t)),
    inRange: inRange,
    contact: down,
    // kPrimaryStylusButton.
    barrel: buttons & 0x02 != 0,
    eraser: inverted,
  );
}

/// Why More's Pen Pressure is off, in words ([why] from [penMenu]).
String penWhyText(AppLocalizations l, String? why, String host) => switch (why) {
  'update' => l.penWhyUpdate(host),
  'uinput' => l.penWhyUinput(host),
  'windows' => l.penWhyWindows,
  _ => l.penWhyOther(host),
};
