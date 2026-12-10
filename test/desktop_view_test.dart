import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/view/desktop_view.dart';

void main() {
  group('DesktopView', () {
    test('fits and letterboxes a wide desktop into a square area', () {
      final v = DesktopView(
        remote: const Size(1920, 1080),
        area: const Size(960, 960),
      );
      expect(v.fitScale, 0.5);
      expect(v.contentRect, const Rect.fromLTWH(0, 210, 960, 540));
    });

    test('maps screen to remote through the letterbox', () {
      final v = DesktopView(
        remote: const Size(1920, 1080),
        area: const Size(960, 960),
      );
      expect(v.toRemote(const Offset(0, 210)), Offset.zero);
      expect(v.toRemote(const Offset(480, 480)), const Offset(960, 540));
      // Taps in the letterbox clamp to the nearest edge rather than escaping.
      expect(v.toRemote(const Offset(10, 0)).dy, 0);
    });

    test('toScreen inverts toRemote', () {
      final v = DesktopView(
        remote: const Size(1280, 800),
        area: const Size(700, 500),
      )..zoomAt(2.5, const Offset(300, 200));
      const r = Offset(640, 400);
      final back = v.toRemote(v.toScreen(r));
      expect((back - r).distance, lessThan(0.001));
    });

    test('zooming keeps the point under the fingers fixed', () {
      final v = DesktopView(
        remote: const Size(1000, 1000),
        area: const Size(500, 500),
      );
      const focal = Offset(200, 300);
      final before = v.toRemote(focal);
      v.zoomAt(3, focal);
      expect((v.toRemote(focal) - before).distance, lessThan(0.001));
    });

    test('zoom is clamped to fit and the maximum', () {
      final v = DesktopView(
        remote: const Size(800, 600),
        area: const Size(800, 600),
      )..zoomAt(0.2, Offset.zero);
      expect(v.zoom, 1);
      v.zoomAt(100, Offset.zero);
      expect(v.zoom, DesktopView.maxZoom);
    });

    test('cannot be panned past the desktop edge', () {
      final v =
          DesktopView(
              remote: const Size(1000, 1000),
              area: const Size(500, 500),
            )
            ..setZoom(2)
            ..panBy(const Offset(10000, 10000));
      expect(v.origin, Offset.zero);
      v.panBy(const Offset(-10000, -10000));
      expect(v.origin, const Offset(-500, -500));
    });

    test('a fitted desktop cannot be panned at all', () {
      final v = DesktopView(
        remote: const Size(1600, 900),
        area: const Size(800, 800),
      )..panBy(const Offset(50, 50));
      expect(v.contentRect.left, 0);
      expect(v.contentRect.top, (800 - 450) / 2);
    });

    test('ensureVisible brings an off-screen point back inside the margin', () {
      final v = DesktopView(
        remote: const Size(1000, 1000),
        area: const Size(500, 500),
      )..setZoom(4, focal: Offset.zero);
      v.ensureVisible(const Offset(900, 900), margin: 40);
      final p = v.toScreen(const Offset(900, 900));
      expect(p.dx, lessThanOrEqualTo(460.001));
      expect(p.dy, lessThanOrEqualTo(460.001));
    });

    // The same cases as the web console's and the viewer's
    // (web/tests/pointer-edge.test.mjs).
    final cases =
        jsonDecode(File('design/edge-scroll-cases.json').readAsStringSync())
            as Map<String, dynamic>;
    Offset at(List<dynamic> p) =>
        Offset((p[0] as num).toDouble(), (p[1] as num).toDouble());
    Size size(List<dynamic> p) =>
        Size((p[0] as num).toDouble(), (p[1] as num).toDouble());
    for (final c in (cases['pointers'] as List).cast<Map<String, dynamic>>()) {
      test('pointer: ${c['name']}', () {
        final kind = switch (c['type']) {
          'mouse' => PointerDeviceKind.mouse,
          'pen' => PointerDeviceKind.stylus,
          _ => throw ArgumentError(c['type']),
        };
        expect(DesktopView.pointsAsMouse(kind), c['mouse']);
      });
    }
    test('an eraser end is a pen too, and a finger is never the mouse', () {
      expect(DesktopView.pointsAsMouse(PointerDeviceKind.invertedStylus), isFalse);
      expect(DesktopView.pointsAsMouse(PointerDeviceKind.touch), isFalse);
      expect(DesktopView.pointsAsMouse(PointerDeviceKind.trackpad), isTrue);
    });
    test("the session screen's stylus hover points without being the mouse", () {
      final src = File(
        'lib/features/session/remote_session_screen.dart',
      ).readAsStringSync();
      expect(src, contains('pen: !DesktopView.pointsAsMouse(e.kind),'));
    });
    for (final c in (cases['push'] as List).cast<Map<String, dynamic>>()) {
      test('edge push: ${c['name']}', () {
        final p = DesktopView.edgePush(
          at(c['at'] as List),
          size(c['area'] as List),
          (c['dt'] as num).toDouble(),
        );
        final want = at(c['push'] as List);
        expect(p.dx, closeTo(want.dx, 0.001));
        expect(p.dy, closeTo(want.dy, 0.001));
      });
    }
    for (final c in (cases['scroll'] as List).cast<Map<String, dynamic>>()) {
      test('edge scroll: ${c['name']}', () {
        final v =
            DesktopView(
                remote: size(c['remote'] as List),
                area: size(c['area'] as List),
              )
              ..setZoom((c['zoom'] as num).toDouble())
              ..centerOn(at(c['center'] as List));
        final pointer = at(c['at'] as List);
        expect(v.edgeScroll(pointer, (c['dt'] as num).toDouble()), c['moved']);
        final origin = at(c['origin'] as List);
        expect(v.origin.dx, closeTo(origin.dx, 0.001));
        expect(v.origin.dy, closeTo(origin.dy, 0.001));
        final under = v.toRemote(pointer);
        final want = at(c['under'] as List);
        expect(under.dx, closeTo(want.dx, 0.001));
        expect(under.dy, closeTo(want.dy, 0.001));
      });
    }

    test('zoomed in, the pointer moves one to one over what shows', () {
      final v =
          DesktopView(
              remote: const Size(1920, 1080),
              area: const Size(1280, 720),
            )
            ..setZoom(4)
            ..centerOn(const Offset(960, 540));
      final before = v.origin;
      final a = v.toRemote(const Offset(400, 360));
      final b = v.toRemote(const Offset(500, 360));
      // 100 screen pixels at 8/3 screen pixels a desktop pixel.
      expect(b.dx - a.dx, closeTo(37.5, 0.001));
      expect(v.edgeScroll(const Offset(500, 360), 0.016), isFalse);
      expect(v.origin, before);
    });

    test('actual size maps one remote pixel to one physical pixel', () {
      final v = DesktopView(
        remote: const Size(1920, 1080),
        area: const Size(960, 540),
      );
      final z = v.actualSizeZoom(2);
      v.setZoom(z);
      expect(v.scale * 2, closeTo(1, 1e-9));
    });

    test('a small desktop may shrink to actual size on a large window', () {
      final v = DesktopView(
        remote: const Size(640, 480),
        area: const Size(1920, 1440),
      );
      final z = v.actualSizeZoom(1);
      expect(z, lessThan(1));
      v
        ..setMinZoom(z)
        ..setZoom(z);
      expect(v.scale, closeTo(1, 1e-9));
      expect(v.contentRect.center, const Offset(960, 720));
    });

    test('resizing the remote keeps the zoom and re-fits the origin', () {
      final v = DesktopView(
        remote: const Size(800, 600),
        area: const Size(800, 600),
      )..resize(remote: const Size(1600, 900));
      expect(v.zoom, 1);
      expect(v.contentRect.width, 800);
    });
  });

  group('showRegion', () {
    test('frames the right monitor of two side by side', () {
      // Two 1920x1080 monitors as one 3840x1080 desktop, in a 1600x900 area.
      final v = DesktopView(
        remote: const Size(3840, 1080),
        area: const Size(1600, 900),
      )..showRegion(const Rect.fromLTWH(1920, 0, 1920, 1080));
      // The monitor fills the area exactly (same aspect ratio).
      expect(v.toScreen(const Offset(1920, 0)).dx, closeTo(0, 1e-6));
      expect(v.toScreen(const Offset(3840, 1080)).dx, closeTo(1600, 1e-6));
      expect(v.toRemote(const Offset(800, 450)).dx, closeTo(2880, 1));
    });

    test('frames the left monitor too', () {
      final v = DesktopView(
        remote: const Size(3840, 1080),
        area: const Size(1600, 900),
      )..showRegion(const Rect.fromLTWH(0, 0, 1920, 1080));
      expect(v.toRemote(Offset.zero), Offset.zero);
      expect(v.toRemote(const Offset(1599, 899)).dx, closeTo(1918.8, 1));
    });
  });

  group('a monitor shown, zoomed in, scrolls under a mouse', () {
    // Two 1920x1080 monitors side by side (RDP, VNC: one picture).
    const right = Rect.fromLTWH(1920, 0, 1920, 1080);
    DesktopView framed() => DesktopView(
      remote: const Size(3840, 1080),
      area: const Size(1600, 900),
    )..showRegion(right);

    test('just framed, its edges do nothing: the next monitor stays away', () {
      final v = framed();
      final before = v.origin;
      expect(v.edgeScroll(const Offset(0, 450), 0.016, within: right), isFalse);
      expect(v.edgeScroll(const Offset(1599, 899), 0.016, within: right), isFalse);
      expect(v.origin, before);
    });

    test('pinched in on a laptop trackpad, it scrolls as far as the monitor', () {
      final v = framed()..zoomAt(2, const Offset(800, 450));
      final left = v.toRemote(const Offset(0, 450)).dx;
      expect(v.edgeScroll(const Offset(0, 450), 0.016, within: right), isTrue);
      expect(v.toRemote(const Offset(0, 450)).dx, lessThan(left));
      // Pushed on and on, it stops at the monitor's own left edge.
      for (var i = 0; i < 400; i++) {
        v.edgeScroll(const Offset(0, 450), 0.05, within: right);
      }
      expect(v.toRemote(Offset.zero).dx, closeTo(1920, 0.5));
      expect(v.edgeScroll(const Offset(0, 450), 0.05, within: right), isFalse);
      // Up and down, as far as its top and bottom.
      for (var i = 0; i < 400; i++) {
        v.edgeScroll(const Offset(800, 899), 0.05, within: right);
      }
      expect(v.toRemote(const Offset(800, 899)).dy, closeTo(1079, 1));
    });

    test("the agent's monitor is its whole picture: Fill, Actual Size and "
        'a pinch all scroll', () {
      // The agent sends just the monitor shown.
      for (final zoom in <void Function(DesktopView)>[
        (v) => v.setZoom(v.coverZoom),
        (v) => v
          ..setMinZoom(v.actualSizeZoom(1))
          ..setZoom(v.actualSizeZoom(1)),
        (v) => v.zoomAt(2, const Offset(206, 400)),
      ]) {
        final v = DesktopView(
          remote: const Size(1920, 1080),
          area: const Size(412, 800),
        );
        zoom(v);
        expect(v.overflows, isTrue);
        expect(v.edgeScroll(const Offset(411, 400), 0.016), isTrue);
      }
    });

    test('the view keeps to the monitor until a zoom or pan leaves it', () {
      // Just framed, and in a window the other way round (letterboxed).
      expect(framed().keepsTo(right), isTrue);
      expect(
        (DesktopView(
          remote: const Size(3840, 1080),
          area: const Size(900, 1600),
        )..showRegion(right)).keepsTo(right),
        isTrue,
      );
      // Pinched in, and edge scrolled inside it as far as it goes.
      final v = framed()..zoomAt(2, const Offset(800, 450));
      expect(v.keepsTo(right), isTrue);
      for (var i = 0; i < 400; i++) {
        v.edgeScroll(const Offset(0, 0), 0.05, within: right);
      }
      expect(v.keepsTo(right), isTrue);
      // A pan (two fingers, the trackpad cursor) into the left monitor.
      expect((v..panBy(const Offset(200, 0))).keepsTo(right), isFalse);
      // Zoomed out past its framing: the left monitor shows too.
      expect((framed()..zoomAt(0.8, const Offset(800, 450))).keepsTo(right), isFalse);
      // The minimap centering the view on the left monitor.
      expect((framed()..centerOn(const Offset(960, 540))).keepsTo(right), isFalse);
      // Pinched in on its left edge: still all inside it, until a pan.
      expect((framed()..zoomAt(2, const Offset(0, 450))).keepsTo(right), isTrue);
      expect(
        (framed()
              ..zoomAt(2, const Offset(0, 450))
              ..panBy(const Offset(50, 0)))
            .keepsTo(right),
        isFalse,
      );
    });

    test('every zoom or pan of the session screen asks whether the monitor '
        'still shows; a pen either end is never the mouse', () {
      final src = File(
        'lib/features/session/remote_session_screen.dart',
      ).readAsStringSync();
      for (final call in <String>[
        '_viewport.zoomAt(factor, e.localPosition);\n        _keepMonitor();',
        '_pokeMinimap();\n          _keepMonitor();',
        '_viewport.panBy(delta);\n        _keepMonitor();',
        '..panBy(focalDelta);\n      _keepMonitor();',
        '_viewport.centerOn(p);\n                                    _keepMonitor();',
      ]) {
        expect(src, contains(call));
      }
      expect(src, isNot(contains('PointerDeviceKind.stylus')));
      expect(
        src,
        contains('bool _isTouch(PointerEvent e) => !DesktopView.pointsAsMouse(e.kind);'),
      );
    });

    test('the session screen lets a shown monitor scroll, and frames it '
        'again only when the window, desktop or monitor changes', () {
      final src = File(
        'lib/features/session/remote_session_screen.dart',
      ).readAsStringSync();
      final follow = src.substring(
        src.indexOf('void _edgeFollow('),
        src.indexOf('_edgeAt = local;'),
      );
      expect(follow, isNot(contains('_monitorShown')));
      expect(src, contains('_viewport.edgeScroll(at, dt, within: _edgeWithin)'));
      expect(
        src,
        contains(
          'if (frame != null && frame != _framedFor) _viewport.showRegion(region!);',
        ),
      );
      expect(
        RegExp(r'showRegion\(').allMatches(src).length,
        2,
        reason: 'the monitor menu and the reframe only',
      );
    });
  });

  test(
    'a wide desktop on an upright phone wastes the screen; fill fixes it',
    () {
      final v = DesktopView(
        remote: const Size(1920, 1080),
        area: const Size(412, 800),
      );
      expect(v.fitWastesArea, isTrue);
      v.setZoom(v.coverZoom);
      // Filled top to bottom, the rest off to the side.
      expect(v.contentRect.height, closeTo(800, 0.5));
      expect(v.visibleRemote.height, closeTo(1080, 0.5));
      expect(v.visibleRemote.width, lessThan(1920));
    },
  );

  test('a desktop the same way round as the screen just fits', () {
    final v = DesktopView(
      remote: const Size(1920, 1080),
      area: const Size(1280, 800),
    );
    expect(v.fitWastesArea, isFalse);
  });

  test('centering on a point moves the view there, within the edges', () {
    final v = DesktopView(
      remote: const Size(1920, 1080),
      area: const Size(412, 800),
    )..setZoom(3);
    v.centerOn(const Offset(960, 540));
    expect(v.visibleRemote.center.dx, closeTo(960, 1));
    v.centerOn(Offset.zero);
    expect(v.visibleRemote.left, closeTo(0, 0.01));
    expect(v.visibleRemote.top, closeTo(0, 0.01));
  });

  test('zoomed out to Actual Size, all of it shows: no minimap', () {
    final v = DesktopView(
      remote: const Size(640, 400),
      area: const Size(1280, 800),
    );
    final actual = v.actualSizeZoom(1);
    v
      ..setMinZoom(actual)
      ..setZoom(actual);
    expect(v.isFitted, isFalse);
    expect(v.overflows, isFalse);
    v.setZoom(2);
    expect(v.overflows, isTrue);
  });
}
