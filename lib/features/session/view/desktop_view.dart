import 'dart:math' as math;
import 'dart:ui';

/// Where the remote desktop sits on screen, and how to map between the two.
///
/// One model serves every input path. A tap, a mouse click and a trackpad
/// cursor all end up as a screen position that has to become a remote pixel,
/// and they must agree on how, or clicks land beside what the user aimed at.
///
/// The desktop is drawn at `scale = fitScale * zoom` with its top-left corner
/// at [origin]. `zoom == 1` is "fit": the whole desktop visible, letterboxed.
class DesktopView {
  DesktopView({required this._remote, required this._area}) {
    _clamp();
  }

  static const double maxZoom = 8;

  Size _remote;
  Size _area;
  double _zoom = 1;
  Offset _origin = Offset.zero;

  Size get remote => _remote;
  Size get area => _area;
  double get zoom => _zoom;
  Offset get origin => _origin;

  /// Screen pixels per remote pixel when fitted.
  double get fitScale {
    if (_remote.isEmpty || _area.isEmpty) return 1;
    return math.min(_area.width / _remote.width, _area.height / _remote.height);
  }

  double get scale => fitScale * _zoom;

  /// The desktop's rectangle in screen coordinates.
  Rect get contentRect => _origin & (_remote * scale);

  bool get isFitted => (_zoom - 1).abs() < 0.001;

  /// Part of the desktop is off screen: zoomed in past fitted. (Zoomed out,
  /// to Actual Size in a big window, all of it shows.)
  bool get overflows => _zoom > 1.001;

  /// The part of the desktop on screen, in remote pixels.
  Rect get visibleRemote {
    final s = scale;
    if (s <= 0) return Rect.zero;
    return Rect.fromLTWH(
      -_origin.dx / s,
      -_origin.dy / s,
      _area.width / s,
      _area.height / s,
    ).intersect(Offset.zero & _remote);
  }

  /// The zoom that fills the area edge to edge, cropping the longer side.
  double get coverZoom {
    final fit = fitScale;
    if (fit <= 0 || _remote.isEmpty) return 1;
    return math.max(
      _area.width / (_remote.width * fit),
      _area.height / (_remote.height * fit),
    );
  }

  /// Whether fitting wastes much of the area: a desktop held the other way
  /// round from the screen, such as a wide desktop on an upright phone.
  bool get fitWastesArea {
    if (_remote.isEmpty || _area.isEmpty) return false;
    final crossed =
        (_area.height > _area.width) != (_remote.height > _remote.width);
    final shown = (_remote * fitScale);
    final used = shown.width * shown.height / (_area.width * _area.height);
    return crossed && used < 0.6;
  }

  /// Pans so [remotePoint] is in the middle of the area, as far as the
  /// edges allow.
  void centerOn(Offset remotePoint) {
    _origin = _area.center(Offset.zero) - remotePoint * scale;
    _clamp();
  }

  /// The zoom at which one remote pixel is one physical screen pixel.
  double actualSizeZoom(double devicePixelRatio) {
    final fit = fitScale;
    if (fit <= 0 || devicePixelRatio <= 0) return 1;
    return 1 / (fit * devicePixelRatio);
  }

  /// Zooming out below fit is only allowed as far as actual size, which is the
  /// one reason to want it: a small remote desktop on a large window.
  double _minZoom = 1;

  void setMinZoom(double value) {
    _minZoom = math.min(1, value);
    _zoom = _zoom.clamp(_minZoom, maxZoom);
    _clamp();
  }

  void resize({Size? remote, Size? area}) {
    if (remote != null && !remote.isEmpty) _remote = remote;
    if (area != null && !area.isEmpty) _area = area;
    _clamp();
  }

  Offset toRemote(Offset screen) {
    final s = scale;
    if (s <= 0) return Offset.zero;
    final p = (screen - _origin) / s;
    return Offset(
      p.dx.clamp(0, math.max(0, _remote.width - 1)),
      p.dy.clamp(0, math.max(0, _remote.height - 1)),
    );
  }

  Offset toScreen(Offset remote) => _origin + remote * scale;

  /// Zooms by [factor] keeping whatever is under [focal] where it is, which is
  /// what makes a pinch feel attached to the fingers.
  void zoomAt(double factor, Offset focal) {
    final anchor = (focal - _origin) / scale;
    _zoom = (_zoom * factor).clamp(_minZoom, maxZoom);
    _origin = focal - anchor * scale;
    _clamp();
  }

  void setZoom(double zoom, {Offset? focal}) {
    zoomAt(zoom / _zoom, focal ?? _area.center(Offset.zero));
  }

  /// Frames [region] (in remote pixels) as large as the area allows, centered,
  /// for looking at one monitor of a desktop that spans several.
  void showRegion(Rect region) {
    if (region.isEmpty || _area.isEmpty) return;
    final fit = fitScale;
    final wanted = math.min(
      _area.width / (region.width * fit),
      _area.height / (region.height * fit),
    );
    _zoom = wanted.clamp(_minZoom, maxZoom);
    _origin = _area.center(Offset.zero) - region.center * scale;
    _clamp();
  }

  /// Whether the view still shows [region] (one monitor framed with
  /// [showRegion]): zoomed at least as far as its framing, all of it on
  /// screen along a side where it fits, and nothing beyond it along a side
  /// where it doesn't. An edge scroll inside it (edgeScroll's within) keeps
  /// it; a zoom out, or a pan or zoom that shows the next monitor, doesn't.
  bool keepsTo(Rect region) {
    if (region.isEmpty || _area.isEmpty || _remote.isEmpty) return false;
    final framed = math
        .min(
          _area.width / (region.width * fitScale),
          _area.height / (region.height * fitScale),
        )
        .clamp(_minZoom, maxZoom);
    if (_zoom < framed - 0.001) return false;
    final s = scale;
    const slack = 0.5;
    bool axis(double o, double lo, double hi, double len) {
      final a = o + lo * s, b = o + hi * s;
      if (b - a <= len + slack) return a >= -slack && b <= len + slack;
      return a <= slack && b >= len - slack;
    }

    return axis(_origin.dx, region.left, region.right, _area.width) &&
        axis(_origin.dy, region.top, region.bottom, _area.height);
  }

  void panBy(Offset delta) {
    _origin += delta;
    _clamp();
  }

  /// Pans the least distance that brings [remotePoint] at least [margin]
  /// screen pixels inside the edge. Used to keep a trackpad cursor in view.
  void ensureVisible(Offset remotePoint, {double margin = 48}) {
    final p = toScreen(remotePoint);
    var dx = 0.0;
    var dy = 0.0;
    final m = math.min(margin, math.min(_area.width, _area.height) / 4);
    if (p.dx < m) dx = m - p.dx;
    if (p.dx > _area.width - m) dx = _area.width - m - p.dx;
    if (p.dy < m) dy = m - p.dy;
    if (p.dy > _area.height - m) dy = _area.height - m - p.dy;
    if (dx != 0 || dy != 0) panBy(Offset(dx, dy));
  }

  /// How far in from each edge a zoomed desktop scrolls under a mouse: 8%
  /// of the shorter side, at least 24 pixels.
  static double edgeMargin(Size area) =>
      math.max(24, 0.08 * math.min(area.width, area.height));

  /// How far to move a zoomed desktop in [dt] seconds with a mouse at
  /// [pointer] in [area]: toward the edge pushed against, 20 margins a
  /// second at the very edge, less the less deep into the margin, nothing
  /// away from the edges. A positive dx moves the desktop right, to show
  /// more of its left. A frame counts at most 50 ms, so a stall never makes
  /// it jump. The web console's and the viewer's pointer-edge.js, held to
  /// the same cases (design/edge-scroll-cases.json).
  static Offset edgePush(Offset pointer, Size area, double dt) {
    final m = edgeMargin(area);
    double depth(double p, double len) {
      final near = math.max(0.0, p), far = math.max(0.0, len - 1 - p);
      if (near < m) return (m - near) / m;
      if (far < m) return -(m - far) / m;
      return 0;
    }

    final step = 20 * m * dt.clamp(0.0, 0.05);
    return Offset(
      depth(pointer.dx, area.width) * step,
      depth(pointer.dy, area.height) * step,
    );
  }

  /// Whether a pointer of [kind] is the mouse: it hides the trackpad cursor
  /// and, zoomed in, pushes against the edges. A stylus isn't: it points
  /// directly where it is, touching or hovering. (A touchpad Android calls
  /// a finger reaches here as a mouse: MainActivity.) The web console's and
  /// the viewer's pointsAsMouse, held to the same cases.
  static bool pointsAsMouse(PointerDeviceKind kind) => switch (kind) {
    PointerDeviceKind.touch ||
    PointerDeviceKind.stylus ||
    PointerDeviceKind.invertedStylus => false,
    _ => true,
  };

  /// A mouse at [pointer] for [dt] seconds: zoomed in, the desktop stays
  /// still while the pointer moves over it, one to one (which is what
  /// zooming in is for), and scrolls only while the pointer pushes against
  /// an edge, as Microsoft's Remote Desktop does. Whether the view moved,
  /// which puts the pointer over another part of the desktop.
  ///
  /// [within] (remote pixels) keeps it to one monitor framed with
  /// [showRegion]: zoomed in past the frame it scrolls as far as the
  /// monitor's edges, never on into the next monitor; along a side where
  /// the monitor fits the area it stays as framed.
  bool edgeScroll(Offset pointer, double dt, {Rect? within}) {
    if (!overflows) return false;
    final before = _origin;
    panBy(edgePush(pointer, _area, dt));
    if (within != null) {
      final s = scale;
      double axis(double now, double was, double lo, double hi, double len) {
        if ((hi - lo) * s <= len + 0.5) return was;
        // Never further out than it was (a frame that started outside).
        final from = len - hi * s, to = -lo * s;
        return now.clamp(math.min(from, was), math.max(to, was));
      }

      _origin = Offset(
        axis(_origin.dx, before.dx, within.left, within.right, _area.width),
        axis(_origin.dy, before.dy, within.top, within.bottom, _area.height),
      );
    }
    return _origin != before;
  }

  /// A desktop smaller than the area is centered; a larger one may not be
  /// dragged so far that empty space shows beside it.
  void _clamp() {
    final content = _remote * scale;
    double axis(double o, double areaLen, double contentLen) {
      if (contentLen <= areaLen) return (areaLen - contentLen) / 2;
      return o.clamp(areaLen - contentLen, 0.0);
    }

    _origin = Offset(
      axis(_origin.dx, _area.width, content.width),
      axis(_origin.dy, _area.height, content.height),
    );
  }
}
