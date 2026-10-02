import 'dart:typed_data';
import 'dart:ui' as ui;

/// A PNG of an RGBA picture, scaled down to at most [maxWidth] pixels wide.
Future<Uint8List?> pngFromRgba(
  Uint8List rgba,
  int width,
  int height, {
  int maxWidth = 320,
}) async {
  if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
    return null;
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
  final descriptor = ui.ImageDescriptor.raw(
    buffer,
    width: width,
    height: height,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  try {
    final codec = await descriptor.instantiateCodec(
      targetWidth: width > maxWidth ? maxWidth : width,
    );
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    codec.dispose();
    return data?.buffer.asUint8List();
  } finally {
    descriptor.dispose();
    buffer.dispose();
  }
}
