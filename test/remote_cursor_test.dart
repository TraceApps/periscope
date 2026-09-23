import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/widgets/remote_cursor.dart';

Uint8List _solid(int w, int h) => Uint8List.fromList(
  List<int>.generate(w * h * 4, (i) => i % 4 == 3 ? 255 : 128),
);

void main() {
  testWidgets('a shape decodes and becomes the cursor', (tester) async {
    final cursor = RemoteCursor();
    addTearDown(cursor.dispose);
    await tester.runAsync(() async {
      cursor.showShape(
        width: 16,
        height: 24,
        hotX: 3,
        hotY: 4,
        rgba: _solid(16, 24),
      );
      for (var i = 0; i < 50 && cursor.mode != RemoteCursorMode.shape; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(cursor.mode, RemoteCursorMode.shape);
    expect(cursor.image!.width, 16);
    expect(cursor.hotspot, const Offset(3, 4));
  });

  testWidgets('a later hide wins over a shape still decoding', (tester) async {
    final cursor = RemoteCursor();
    addTearDown(cursor.dispose);
    await tester.runAsync(() async {
      cursor
        ..showShape(width: 8, height: 8, hotX: 0, hotY: 0, rgba: _solid(8, 8))
        ..hide();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    expect(cursor.mode, RemoteCursorMode.hidden);
    expect(cursor.image, isNull);
  });

  testWidgets('the view puts the hotspot on the position', (tester) async {
    final cursor = RemoteCursor();
    addTearDown(cursor.dispose);
    await tester.runAsync(() async {
      cursor.showShape(
        width: 10,
        height: 10,
        hotX: 4,
        hotY: 6,
        rgba: _solid(10, 10),
      );
      for (var i = 0; i < 50 && cursor.mode != RemoteCursorMode.shape; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    final at = ValueNotifier<Offset?>(const Offset(100, 100));
    addTearDown(at.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: RemoteCursorView(cursor: cursor, position: at, scale: 2),
            ),
          ],
        ),
      ),
    );
    final box = tester.getTopLeft(find.byType(RawImage));
    expect(box, const Offset(100 - 8, 100 - 12));

    at.value = null;
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
  });
}
