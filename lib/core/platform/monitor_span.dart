import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One of this computer's monitors, in the desktop's own units: physical
/// pixels on Windows, logical ones on Linux (where [scale] makes them
/// physical).
@immutable
class LocalMonitor {
  const LocalMonitor({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.scale,
    required this.primary,
  });

  final int x;
  final int y;
  final int width;
  final int height;
  final double scale;
  final bool primary;

  static LocalMonitor? fromMap(Object? value) {
    if (value is! Map) return null;
    int i(String key) => (value[key] as num?)?.toInt() ?? 0;
    return LocalMonitor(
      x: i('x'),
      y: i('y'),
      width: i('width'),
      height: i('height'),
      scale: (value['scale'] as num?)?.toDouble() ?? 1,
      primary: value['primary'] == true,
    );
  }
}

/// The monitors a session spans, worked out: the remote desktop's monitors
/// in physical pixels, and where the window goes, in the desktop's units.
@immutable
class SpanLayout {
  const SpanLayout({required this.monitors, required this.window});

  /// For the server: each monitor in physical pixels.
  final List<LocalMonitor> monitors;

  /// Where the window goes, in the units the platform places it in.
  final ({int x, int y, int width, int height}) window;

  /// The remote desktop's size, which the window matches pixel for pixel.
  ({int width, int height}) get desktop {
    final left = monitors.map((m) => m.x).reduce(math.min);
    final top = monitors.map((m) => m.y).reduce(math.min);
    final right = monitors.map((m) => m.x + m.width).reduce(math.max);
    final bottom = monitors.map((m) => m.y + m.height).reduce(math.max);
    return (width: right - left, height: bottom - top);
  }

  /// [monitors] as the platform reported them, or null when there is
  /// nothing to span (one monitor) or it can't be one picture pixel for
  /// pixel (monitors at different scales). [physicalUnits]: the platform
  /// reports physical pixels already (Windows).
  static SpanLayout? of(
    List<LocalMonitor> monitors, {
    required bool physicalUnits,
  }) {
    if (monitors.length < 2) return null;
    final scale = monitors.first.scale;
    if (monitors.any((m) => (m.scale - scale).abs() > 0.01)) return null;
    final left = monitors.map((m) => m.x).reduce(math.min);
    final top = monitors.map((m) => m.y).reduce(math.min);
    final right = monitors.map((m) => m.x + m.width).reduce(math.max);
    final bottom = monitors.map((m) => m.y + m.height).reduce(math.max);
    final f = physicalUnits ? 1.0 : scale;
    return SpanLayout(
      monitors: <LocalMonitor>[
        for (final m in monitors)
          LocalMonitor(
            x: (m.x * f).round(),
            y: (m.y * f).round(),
            width: (m.width * f).round(),
            height: (m.height * f).round(),
            scale: m.scale,
            primary: m.primary,
          ),
      ],
      window: (x: left, y: top, width: right - left, height: bottom - top),
    );
  }
}

/// Spreads the window across every monitor, for an RDP session that uses
/// them all (as Windows' own client does with "use all my monitors").
///
/// Windows and Linux on X11 place the window themselves; KDE Plasma on
/// Wayland is asked through a KWin script, since a Wayland app can't place
/// its own window. Other Wayland desktops (GNOME) can't, so [supported] is
/// false there. See the runners' "app.periscope/monitors" channel.
class MonitorSpan {
  MonitorSpan._();

  static final MonitorSpan instance = MonitorSpan._();

  static const MethodChannel _channel = MethodChannel('app.periscope/monitors');

  bool? _supported;
  bool _spanned = false;

  bool get spanned => _spanned;

  Future<bool> get supported async {
    if (kIsWeb || !(Platform.isLinux || Platform.isWindows)) return false;
    return _supported ??= await () async {
      try {
        return await _channel.invokeMethod<String>('method') != null;
      } catch (_) {
        return false;
      }
    }();
  }

  Future<List<LocalMonitor>> monitors() async {
    try {
      final list = await _channel.invokeMethod<List<Object?>>('list');
      return <LocalMonitor>[...?list?.map(LocalMonitor.fromMap).nonNulls];
    } catch (_) {
      return const <LocalMonitor>[];
    }
  }

  /// The layout to span with now, or null when this computer can't or
  /// needn't (one monitor, mixed scales, a desktop that can't place it).
  Future<SpanLayout?> layout() async {
    if (!await supported) return null;
    return SpanLayout.of(await monitors(), physicalUnits: Platform.isWindows);
  }

  Future<void> span(SpanLayout layout) async {
    final w = layout.window;
    try {
      await _channel.invokeMethod<void>('span', <String, int>{
        'x': w.x,
        'y': w.y,
        'width': w.width,
        'height': w.height,
      });
      _spanned = true;
    } catch (_) {}
  }

  Future<void> unspan() async {
    if (!_spanned) return;
    _spanned = false;
    try {
      await _channel.invokeMethod<void>('unspan');
    } catch (_) {}
  }
}
