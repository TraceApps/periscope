import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../theme/tokens.dart';

/// A person: their photo, or their initial on a quiet circle where they
/// have none, the same everywhere a person shows (the web console's Avatar
/// too). [picture]: when it was set, from the server; [id]: whose.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    required this.name,
    this.id,
    this.picture,
    this.radius = 18,
    super.key,
  });

  final String name;
  final int? id;
  final int? picture;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final initial = Text(
      name.isEmpty ? '?' : name.characters.first.toUpperCase(),
      style: TextStyle(
        color: c.accent,
        fontWeight: FontWeight.w600,
        fontSize: radius * 0.8,
      ),
    );
    final server = AppScope.of(context).server;
    final uri = id != null && picture != null
        ? server?.personPictureUri(id!, picture!)
        : null;
    return CircleAvatar(
      radius: radius,
      backgroundColor: c.surfaceHigh,
      child: uri == null
          ? initial
          : ClipOval(
              child: Image.network(
                uri.toString(),
                headers: server!.pictureHeaders,
                width: radius * 2,
                height: radius * 2,
                // Decoded at the size it shows, whatever size it came in.
                cacheWidth:
                    (radius * 2 * MediaQuery.devicePixelRatioOf(context))
                        .ceil(),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => initial,
              ),
            ),
    );
  }
}

/// [bytes] (an image someone picked) as a 256-pixel square PNG, cut from
/// its middle, for their photo; the web console makes the same. Only the
/// pixels come along, not the file's metadata (where a phone took it).
/// Null when it isn't a picture this can read.
Future<Uint8List?> squarePhoto(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final side = image.width < image.height ? image.width : image.height;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      image,
      Rect.fromLTWH(
        (image.width - side) / 2,
        (image.height - side) / 2,
        side.toDouble(),
        side.toDouble(),
      ),
      const Rect.fromLTWH(0, 0, 256, 256),
      Paint()..filterQuality = FilterQuality.high,
    );
    final square = await recorder.endRecording().toImage(256, 256);
    final png = await square.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    square.dispose();
    codec.dispose();
    return png?.buffer.asUint8List();
  } on Object {
    return null;
  }
}
