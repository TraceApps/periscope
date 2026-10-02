import 'dart:typed_data';
import 'dart:ui' as ui;

/// A PNG of an RGBA picture, scaled down to fit [maxWidth] by [maxHeight]
/// pixels (a tall or stacked-monitor screen is held to the height too), and
/// smaller again until it weighs no more than [maxBytes], which is what the
/// server accepts. Null if it can't be made small enough.
Future<Uint8List?> pngFromRgba(
  Uint8List rgba,
  int width,
  int height, {
  int maxWidth = 320,
  int maxHeight = 200,
  int maxBytes = 280000,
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
    var target = width;
    if (target > maxWidth) target = maxWidth;
    if (height * target > maxHeight * width) {
      target = (maxHeight * width / height).floor();
    }
    for (var attempt = 0; attempt < 4 && target >= 16; attempt++) {
      final codec = await descriptor.instantiateCodec(targetWidth: target);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      final png = data?.buffer.asUint8List();
      if (png != null && png.length <= maxBytes) return png;
      target ~/= 2;
    }
    return null;
  } finally {
    descriptor.dispose();
    buffer.dispose();
  }
}

/// Whether an RGBA picture is blank: almost no pixel lit (or none opaque), as
/// a texture that isn't ready or a screen that is off gives. Not sent to the
/// server, so it can't replace the last good picture of a computer.
bool isBlankPicture(Uint8List rgba) {
  var seen = 0;
  var lit = 0;
  for (var i = 0; i + 3 < rgba.length; i += 16) {
    seen++;
    if (rgba[i + 3] > 0 && rgba[i] + rgba[i + 1] + rgba[i + 2] > 24) lit++;
  }
  return seen == 0 || lit < seen * 0.005;
}
