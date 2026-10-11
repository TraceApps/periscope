import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/widgets/person_avatar.dart';

/// A photo someone picks is cut from its middle to a 256-pixel square (the
/// web console makes the same), and a file that isn't a picture is refused.
void main() {
  testWidgets('a wide photo becomes a 256-pixel square', (tester) async {
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 800, 400),
        Paint()..color = const Color(0xFF2266AA),
      );
      final wide = await recorder.endRecording().toImage(800, 400);
      final png = (await wide.toByteData(format: ui.ImageByteFormat.png))!
          .buffer
          .asUint8List();
      final square = await squarePhoto(png);
      expect(square, isNotNull);
      final codec = await ui.instantiateImageCodec(square!);
      final frame = await codec.getNextFrame();
      expect((frame.image.width, frame.image.height), (256, 256));
    });
  });

  testWidgets("a file that isn't a picture is refused", (tester) async {
    await tester.runAsync(() async {
      expect(await squarePhoto(Uint8List.fromList('<html>'.codeUnits)), isNull);
    });
  });
}
