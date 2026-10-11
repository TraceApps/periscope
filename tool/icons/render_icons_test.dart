// Renders Periscope's app icons from the same painter the app draws its mark
// with, so the launcher, the window and the app never disagree.
//
//   flutter test tool/icons/render_icons_test.dart
//
// Writes the Android legacy and adaptive icons, the Linux window icon, the
// Windows .ico, and the web console's (its favicon, and the icons it's
// installed with as an app). Run it again after changing MarkPainter or the
// brand colors.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/widgets/periscope_mark.dart';

// Graphite, as the app's surfaces, with the mark in brass, its accent: the
// icon looks like what opens (design/tokens.json dark surface and accent).
const _from = Color(0xFF262A30);
const _to = Color(0xFF16181C);
const _glyph = Color(0xFFE2B451);

/// The full mark on its gradient tile, filling [size].
Future<Uint8List> _tile(int size) => _render(size, (canvas) {
  const MarkPainter(
    from: _from,
    to: _to,
    glyph: _glyph,
  ).paint(canvas, Size.square(size.toDouble()));
});

/// The glyph alone in white, sized for an adaptive icon's foreground layer:
/// 108 units square, of which the launcher may show as little as the middle
/// 66, so the glyph stays inside that.
Future<Uint8List> _foreground(int size) => _render(size, (canvas) {
  final unit = size / 108;
  canvas.translate(22 * unit, 22 * unit);
  const MarkPainter(
    from: _from,
    to: _to,
    glyph: _glyph,
    tile: false,
  ).paint(canvas, Size.square(64 * unit));
});

/// The mark with its gradient filling the whole square (no rounded tile):
/// for an installed web app, whose icon the system cuts to its own shape (a
/// circle, a squircle) and iOS, which shows a transparent corner as black.
/// The glyph is drawn [glyph] of the size, inside the middle that's always
/// shown.
Future<Uint8List> _bleed(int size, double glyph) => _render(size, (canvas) {
  final s = size.toDouble();
  final rect = Rect.fromLTWH(0, 0, s, s);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = const LinearGradient(
        colors: <Color>[_from, _to],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(rect),
  );
  canvas.drawRect(
    rect,
    Paint()
      ..shader = LinearGradient(
        colors: <Color>[
          Colors.white.withValues(alpha: 0.10),
          Colors.white.withValues(alpha: 0),
        ],
        begin: Alignment.topCenter,
        end: Alignment.center,
      ).createShader(rect),
  );
  final g = s * glyph;
  canvas.translate((s - g) / 2, (s - g) / 2);
  const MarkPainter(
    from: _from,
    to: _to,
    glyph: _glyph,
    tile: false,
  ).paint(canvas, Size.square(g));
});

Future<Uint8List> _render(int size, void Function(Canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// An .ico holding PNG images, which Windows has read since Vista.
Uint8List _ico(List<(int, Uint8List)> images) {
  final out = BytesBuilder();
  final header = ByteData(6)
    ..setUint16(0, 0, Endian.little)
    ..setUint16(2, 1, Endian.little)
    ..setUint16(4, images.length, Endian.little);
  out.add(header.buffer.asUint8List());
  var offset = 6 + 16 * images.length;
  for (final (size, png) in images) {
    final entry = ByteData(16)
      ..setUint8(0, size >= 256 ? 0 : size)
      ..setUint8(1, size >= 256 ? 0 : size)
      ..setUint16(4, 1, Endian.little)
      ..setUint16(6, 32, Endian.little)
      ..setUint32(8, png.length, Endian.little)
      ..setUint32(12, offset, Endian.little);
    out.add(entry.buffer.asUint8List());
    offset += png.length;
  }
  for (final (_, png) in images) {
    out.add(png);
  }
  return out.toBytes();
}

void _write(String path, List<int> bytes) {
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes);
}

void main() {
  testWidgets('render app icons', (tester) async {
    await tester.runAsync(() async {
      const res = 'android/app/src/main/res';
      const densities = <String, double>{
        'mdpi': 1,
        'hdpi': 1.5,
        'xhdpi': 2,
        'xxhdpi': 3,
        'xxxhdpi': 4,
      };
      for (final MapEntry(key: d, value: k) in densities.entries) {
        _write(
          '$res/mipmap-$d/ic_launcher.png',
          await _tile((48 * k).round()),
        );
        _write(
          '$res/mipmap-$d/ic_launcher_foreground.png',
          await _foreground((108 * k).round()),
        );
      }

      _write('linux/runner/resources/app_icon.png', await _tile(256));

      // The web console's: its favicon, and its icons as an installed app.
      const web = 'rust/crates/periscope-server/web/public';
      _write('$web/favicon.ico', <int>[
        ..._ico(<(int, Uint8List)>[
          for (final s in <int>[16, 32, 48]) (s, await _tile(s)),
        ]),
      ]);
      _write('$web/icons/icon-192.png', await _tile(192));
      _write('$web/icons/icon-512.png', await _tile(512));
      // Cut to a circle or a squircle by the system: the glyph stays in
      // the middle 80% that's always shown.
      _write('$web/icons/maskable-512.png', await _bleed(512, 0.8));
      _write('$web/icons/apple-touch-icon.png', await _bleed(180, 1));

      // The agent's own (its .exe, and Windows' notifications from it).
      _write('rust/crates/periscope-agent/icons/periscope-agent.ico', <int>[
        ..._ico(<(int, Uint8List)>[
          for (final s in <int>[16, 20, 24, 32, 40, 48, 64, 256])
            (s, await _tile(s)),
        ]),
      ]);

      _write('windows/runner/resources/app_icon.ico', <int>[
        ..._ico(<(int, Uint8List)>[
          for (final s in <int>[16, 24, 32, 48, 64, 128, 256])
            (s, await _tile(s)),
        ]),
      ]);
    });
  });
}
