// Renders Periscope's app icons from the same painter the app draws its mark
// with, so the launcher, the window and the app never disagree.
//
//   flutter test tool/icons/render_icons_test.dart
//
// Writes the Android legacy and adaptive icons, the Linux window icon and the
// Windows .ico. Run it again after changing MarkPainter or the brand colors.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/widgets/periscope_mark.dart';

const _from = Color(0xFF45D6C6);
const _to = Color(0xFF3B9BFF);

/// The full mark on its gradient tile, filling [size].
Future<Uint8List> _tile(int size) => _render(size, (canvas) {
  const MarkPainter(
    from: _from,
    to: _to,
    glyph: Colors.white,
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
    glyph: Colors.white,
    tile: false,
  ).paint(canvas, Size.square(64 * unit));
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

      _write('windows/runner/resources/app_icon.ico', <int>[
        ..._ico(<(int, Uint8List)>[
          for (final s in <int>[16, 24, 32, 48, 64, 128, 256])
            (s, await _tile(s)),
        ]),
      ]);
    });
  });
}
