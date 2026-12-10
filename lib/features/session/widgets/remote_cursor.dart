import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'cursor_arrow.g.dart';

/// What the remote side wants the pointer to look like.
enum RemoteCursorMode {
  /// The local system arrow. Also the state before the server says anything.
  system,

  /// No pointer, as over a video or a game.
  hidden,

  /// A server-supplied image.
  shape,
}

/// Holds the current remote pointer image.
///
/// Decoding is asynchronous, so a newer shape can arrive while an older one
/// is still decoding; a generation counter makes sure the last one sent is
/// the one that shows, whatever order the decodes finish in.
class RemoteCursor extends ChangeNotifier {
  RemoteCursorMode _mode = RemoteCursorMode.system;
  ui.Image? _image;
  Offset _hotspot = Offset.zero;
  int _generation = 0;

  RemoteCursorMode get mode => _mode;
  ui.Image? get image => _image;
  Offset get hotspot => _hotspot;

  void showSystem() => _set(RemoteCursorMode.system, null, Offset.zero);

  void hide() => _set(RemoteCursorMode.hidden, null, Offset.zero);

  void showShape({
    required int width,
    required int height,
    required int hotX,
    required int hotY,
    required Uint8List rgba,
  }) {
    final generation = ++_generation;
    ui.decodeImageFromPixels(rgba, width, height, ui.PixelFormat.rgba8888, (
      image,
    ) {
      if (generation != _generation) {
        image.dispose();
        return;
      }
      _set(
        RemoteCursorMode.shape,
        image,
        Offset(hotX.toDouble(), hotY.toDouble()),
        keepGeneration: true,
      );
    });
  }

  void _set(
    RemoteCursorMode mode,
    ui.Image? image,
    Offset hotspot, {
    bool keepGeneration = false,
  }) {
    if (!keepGeneration) _generation++;
    final old = _image;
    _mode = mode;
    _image = image;
    _hotspot = hotspot;
    if (old != null && !identical(old, image)) old.dispose();
    notifyListeners();
  }

  @override
  void dispose() {
    _image?.dispose();
    _image = null;
    super.dispose();
  }
}

/// Draws [cursor] with its hotspot at [position], scaled by [scale].
class RemoteCursorView extends StatelessWidget {
  const RemoteCursorView({
    required this.cursor,
    required this.position,
    required this.scale,
    this.fallback,
    super.key,
  });

  /// Draws at a fixed [at], for positions that are already rebuilt with
  /// their parent (the trackpad cursor).
  RemoteCursorView.at({
    required this.cursor,
    required Offset? at,
    required this.scale,
    this.fallback,
    super.key,
  }) : position = _Fixed(at);

  final RemoteCursor cursor;
  final ValueListenable<Offset?> position;

  /// Logical pixels per cursor pixel.
  final double scale;

  /// Drawn when the server has not supplied a shape (system mode). Null
  /// means the system cursor is already visible and nothing should be drawn.
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[cursor, position]),
        builder: (context, _) {
          final at = position.value;
          if (at == null) return const SizedBox.shrink();
          final Widget child;
          final Offset hot;
          switch (cursor.mode) {
            case RemoteCursorMode.hidden:
              return const SizedBox.shrink();
            case RemoteCursorMode.system:
              final f = fallback;
              if (f == null) return const SizedBox.shrink();
              child = f;
              // The fallback arrow's tip (design/cursor.json).
              hot = cursorArrowHotspot;
            case RemoteCursorMode.shape:
              final image = cursor.image;
              if (image == null) return const SizedBox.shrink();
              child = RawImage(
                image: image,
                width: image.width * scale,
                height: image.height * scale,
                filterQuality: scale == 1
                    ? FilterQuality.none
                    : FilterQuality.medium,
              );
              hot = cursor.hotspot * scale;
          }
          return Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Positioned(
                left: at.dx - hot.dx,
                top: at.dy - hot.dy,
                child: child,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Fixed implements ValueListenable<Offset?> {
  const _Fixed(this.value);

  @override
  final Offset? value;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
