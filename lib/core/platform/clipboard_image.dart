import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A picture on the system clipboard, as PNG, either way: GTK's on Linux
/// (linux/runner/my_application.cc), Windows' PNG or bitmap
/// (windows/runner/flutter_window.cpp), Android's shared file
/// (MainActivity). Flutter's own clipboard only has text.
class ClipboardImage {
  ClipboardImage._();

  static bool get supported =>
      !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isAndroid);

  static const MethodChannel _channel = MethodChannel(
    'app.periscope/clipboard',
  );

  /// Counts the copies made, anywhere: a picture is read only when this has
  /// moved. Null where it can't be told.
  static Future<int?> stamp() async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<int>('stamp');
    } catch (_) {
      return null;
    }
  }

  /// The picture on the clipboard, as PNG; null when there's none.
  static Future<Uint8List?> read() async {
    if (!supported) return null;
    try {
      final value = await _channel.invokeMethod<Object?>('image');
      if (value is Uint8List) return value;
      if (value is Map) {
        final png = value['png'];
        if (png is Uint8List) return png;
        final dib = value['dib'];
        if (dib is Uint8List) return await pngFromDib(dib);
      }
    } catch (_) {
      // Nothing readable: none, as far as this is concerned.
    }
    return null;
  }

  /// Copies [png]. Whether it went on the clipboard.
  static Future<bool> put(Uint8List png) async {
    if (!supported) return false;
    try {
      if (Platform.isWindows) {
        // As a bitmap too, for the apps that take nothing else (Paint).
        final dib = await dibFromPng(png);
        return await _channel.invokeMethod<bool>('putImage', <String, Object>{
              'png': png,
              'dib': ?dib,
            }) ??
            false;
      }
      return await _channel.invokeMethod<bool>('putImage', png) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// A device-independent bitmap (a BITMAPINFOHEADER, then its pixels, as
  /// Windows copies one) as PNG: with a BMP file's header before it,
  /// Flutter decodes it.
  @visibleForTesting
  static Future<Uint8List?> pngFromDib(Uint8List dib) async {
    if (dib.length < 40) return null;
    final info = ByteData.sublistView(dib);
    final headerSize = info.getUint32(0, Endian.little);
    final bitCount = info.getUint16(14, Endian.little);
    final compression = info.getUint32(16, Endian.little);
    var colors = info.getUint32(32, Endian.little);
    if (colors == 0 && bitCount <= 8) colors = 1 << bitCount;
    // Bit masks follow a plain 40-byte header when it says so (BI_BITFIELDS).
    final masks = headerSize == 40 && compression == 3 ? 12 : 0;
    final offset = 14 + headerSize + masks + colors * 4;
    final bmp = Uint8List(14 + dib.length);
    ByteData.sublistView(bmp)
      ..setUint8(0, 0x42)
      ..setUint8(1, 0x4d)
      ..setUint32(2, bmp.length, Endian.little)
      ..setUint32(10, offset, Endian.little);
    bmp.setRange(14, bmp.length, dib);
    try {
      final codec = await ui.instantiateImageCodec(bmp);
      final image = (await codec.getNextFrame()).image;
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return png?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// [png] as a device-independent bitmap: 32 bits a pixel, bottom row
  /// first, as Windows keeps them.
  @visibleForTesting
  static Future<Uint8List?> dibFromPng(Uint8List png) async {
    try {
      final codec = await ui.instantiateImageCodec(png);
      final image = (await codec.getNextFrame()).image;
      final (w, h) = (image.width, image.height);
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      if (rgba == null) return null;
      final out = Uint8List(40 + w * h * 4);
      ByteData.sublistView(out)
        ..setUint32(0, 40, Endian.little)
        ..setInt32(4, w, Endian.little)
        ..setInt32(8, h, Endian.little)
        ..setUint16(12, 1, Endian.little)
        ..setUint16(14, 32, Endian.little)
        ..setUint32(20, w * h * 4, Endian.little);
      final src = rgba.buffer.asUint8List();
      for (var y = 0; y < h; y++) {
        final from = (h - 1 - y) * w * 4;
        var to = 40 + y * w * 4;
        for (var x = 0; x < w * 4; x += 4) {
          out[to++] = src[from + x + 2];
          out[to++] = src[from + x + 1];
          out[to++] = src[from + x];
          out[to++] = src[from + x + 3];
        }
      }
      return out;
    } catch (_) {
      return null;
    }
  }
}
