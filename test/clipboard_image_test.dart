import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/platform/clipboard_image.dart';

/// A 3x2 picture: red, green, blue on top; white, black, half-see-through
/// below.
Future<Uint8List> _png() async {
  final pixels = Uint8List.fromList(<int>[
    255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, //
    255, 255, 255, 255, 0, 0, 0, 255, 10, 20, 30, 128,
  ]);
  final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
  final descriptor = ui.ImageDescriptor.raw(
    buffer,
    width: 3,
    height: 2,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final image =
      (await (await descriptor.instantiateCodec()).getNextFrame()).image;
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

Future<List<int>> _rgba(Uint8List png) async {
  final image = (await (await ui.instantiateImageCodec(
    png,
  )).getNextFrame()).image;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  return data!.buffer.asUint8List();
}

void main() {
  test("a picture survives Windows' bitmap, both ways", () async {
    await TestWidgetsFlutterBinding.ensureInitialized().runAsync(() async {
      final png = await _png();
      final dib = await ClipboardImage.dibFromPng(png);
      expect(dib, isNotNull);
      // 40-byte header, 32 bits a pixel, bottom row first as BGRA.
      expect(dib!.length, 40 + 3 * 2 * 4);
      expect(dib.sublist(40, 44), <int>[255, 255, 255, 255]);
      final back = await ClipboardImage.pngFromDib(dib);
      expect(back, isNotNull);
      final opaque = (await _rgba(back!)).sublist(0, 20);
      expect(opaque, (await _rgba(png)).sublist(0, 20));
    });
  });
}
