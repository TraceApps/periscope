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

  /// Positions a zoomed desktop so the pointer's place in the window matches
  /// its place on the desktop: at the right edge of the window, the right edge
  /// of the desktop is showing. A mouse needs no other way to pan.
  void followPointer(Offset screen) {
    final content = _remote * scale;
    double axis(double pos, double areaLen, double contentLen) {
      if (contentLen <= areaLen) return (areaLen - contentLen) / 2;
      final t = (pos / areaLen).clamp(0.0, 1.0);
      return -(contentLen - areaLen) * t;
    }

    _origin = Offset(
      axis(screen.dx, _area.width, content.width),
      axis(screen.dy, _area.height, content.height),
    );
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
