import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/input/touch_interpreter.dart';

/// Records actions as short strings so sequences read naturally in asserts.
class _Log implements TouchActions {
  final List<String> events = <String>[];

  String _p(Offset o) => '${o.dx.round()},${o.dy.round()}';

  @override
  void pointerAt(Offset local) => events.add('at ${_p(local)}');
  @override
  void pointerBy(Offset delta) => events.add('by ${_p(delta)}');
  @override
  void press(int button) => events.add('press $button');
  @override
  void release(int button) => events.add('release $button');
  @override
  void click(int button, {Offset? at}) =>
      events.add(at == null ? 'click $button' : 'click $button @${_p(at)}');
  @override
  void twoFingerDrag(Offset delta) => events.add('scroll ${_p(delta)}');
  @override
  void pinch(double scale, Offset focal, Offset focalDelta) =>
      events.add('pinch ${scale > 1 ? 'out' : 'in'}');
  @override
  void longPressArmed() => events.add('armed');
  @override
  void threeFingerTap() => events.add('three');
}

void main() {
  late _Log log;
  late TouchInterpreter t;

  void run(TouchMode mode, void Function(FakeAsync async) body) {
    fakeAsync((async) {
      log = _Log();
      t = TouchInterpreter(log, mode: mode)
        ..now = () => DateTime(2026).add(async.elapsed);
      body(async);
      t.dispose();
    });
  }

  const ms = Duration(milliseconds: 1);

  group('direct', () {
    test('tap clicks where the finger was', () {
      run(TouchMode.direct, (a) {
        t.down(1, const Offset(100, 200));
        a.elapse(ms * 80);
        t.up(1);
        expect(log.events, <String>['click 0 @100,200']);
      });
    });

    test('a second tap nearby snaps onto the first for a double-click', () {
      run(TouchMode.direct, (a) {
        t.down(1, const Offset(100, 100));
        a.elapse(ms * 60);
        t.up(1);
        a.elapse(ms * 120);
        t.down(2, const Offset(110, 108));
        a.elapse(ms * 60);
        t.up(2);
        expect(log.events, <String>['click 0 @100,100', 'click 0 @100,100']);
      });
    });

    test('a tap far away does not snap', () {
      run(TouchMode.direct, (a) {
        t.down(1, const Offset(100, 100));
        t.up(1);
        a.elapse(ms * 100);
        t.down(2, const Offset(300, 100));
        t.up(2);
        expect(log.events.last, 'click 0 @300,100');
      });
    });

    test('drag presses at the start and releases at the end', () {
      run(TouchMode.direct, (a) {
        t.down(1, const Offset(10, 10));
        a.elapse(ms * 150);
        t.move(1, const Offset(60, 10));
        t.move(1, const Offset(90, 10));
        t.up(1);
        expect(log.events, <String>[
          'at 10,10',
          'press 0',
          'at 60,10',
          'at 90,10',
          'release 0',
        ]);
      });
    });

    test('long press then lift is a right click', () {
      run(TouchMode.direct, (a) {
        t.down(1, const Offset(50, 50));
        a.elapse(ms * 500);
        t.up(1);
        expect(log.events, <String>['armed', 'click 2 @50,50']);
      });
    });

    test('long press then slide hovers without a button', () {
      run(TouchMode.direct, (a) {
        t.down(1, const Offset(50, 50));
        a.elapse(ms * 500);
        t.move(1, const Offset(90, 50));
        t.up(1);
        expect(log.events, <String>['armed', 'at 90,50']);
      });
    });

    test('a second finger arriving just after the first makes a pinch', () {
      run(TouchMode.direct, (a) {
        t.down(1, const Offset(100, 100));
        t.move(1, const Offset(90, 100)); // moved past slop within 100ms
        a.elapse(ms * 30);
        t.down(2, const Offset(200, 100));
        t.move(2, const Offset(260, 100));
        t.move(1, const Offset(40, 100));
        t.up(1);
        t.up(2);
        expect(log.events, isNot(contains('press 0')));
        expect(log.events, contains('pinch out'));
      });
    });
  });

  group('trackpad', () {
    test('drag moves the cursor relatively without a button', () {
      run(TouchMode.trackpad, (a) {
        t.down(1, const Offset(100, 100));
        t.move(1, const Offset(120, 100));
        t.move(1, const Offset(130, 110));
        t.up(1);
        expect(log.events, <String>['by 20,0', 'by 10,10']);
      });
    });

    test('tap clicks at the cursor', () {
      run(TouchMode.trackpad, (a) {
        t.down(1, const Offset(100, 100));
        t.up(1);
        expect(log.events, <String>['click 0']);
      });
    });

    test('tap then press and drag holds the left button', () {
      run(TouchMode.trackpad, (a) {
        t.down(1, const Offset(100, 100));
        t.up(1);
        a.elapse(ms * 150);
        t.down(2, const Offset(100, 100));
        t.move(2, const Offset(140, 100));
        t.up(2);
        expect(log.events, <String>[
          'click 0',
          'press 0',
          'by 40,0',
          'release 0',
        ]);
      });
    });

    test('long press then slide is a left drag', () {
      run(TouchMode.trackpad, (a) {
        t.down(1, const Offset(100, 100));
        a.elapse(ms * 500);
        t.move(1, const Offset(130, 100));
        t.up(1);
        expect(log.events, <String>[
          'armed',
          'press 0',
          'by 30,0',
          'release 0',
        ]);
      });
    });

    test('a cursor move becomes a scroll when a second finger joins', () {
      run(TouchMode.trackpad, (a) {
        t.down(1, const Offset(100, 100));
        t.move(1, const Offset(100, 115));
        t.down(2, const Offset(160, 115));
        t.move(1, const Offset(100, 160));
        t.move(2, const Offset(160, 160));
        t.up(1);
        t.up(2);
        expect(log.events.first, 'by 0,15');
        expect(log.events.where((e) => e.startsWith('scroll')), isNotEmpty);
        expect(log.events, isNot(contains('press 0')));
      });
    });
  });

  group('both modes', () {
    for (final mode in TouchMode.values) {
      test('two-finger tap is a right click ($mode)', () {
        run(mode, (a) {
          t.down(1, const Offset(100, 100));
          t.down(2, const Offset(140, 100));
          a.elapse(ms * 90);
          t.up(1);
          t.up(2);
          expect(log.events.single, startsWith('click 2'));
        });
      });

      test('two fingers moving together scroll ($mode)', () {
        run(mode, (a) {
          t.down(1, const Offset(100, 100));
          t.down(2, const Offset(140, 100));
          t.move(1, const Offset(100, 130));
          t.move(2, const Offset(140, 130));
          t.up(1);
          t.up(2);
          expect(log.events, isNotEmpty);
          expect(log.events.every((e) => e.startsWith('scroll')), isTrue);
        });
      });

      test('spreading fingers pinches, not scrolls ($mode)', () {
        run(mode, (a) {
          t.down(1, const Offset(100, 100));
          t.down(2, const Offset(140, 100));
          t.move(1, const Offset(60, 100));
          t.move(2, const Offset(180, 100));
          t.up(1);
          t.up(2);
          expect(log.events, isNotEmpty);
          expect(log.events.every((e) => e == 'pinch out'), isTrue);
        });
      });

      // A real pinch on a phone: fingers far apart, and the hand drifting
      // as they spread. The midpoint moves 16px before the spread changes
      // 12%, which used to lock the gesture into a scroll.
      test('a pinch that drifts is still a pinch ($mode)', () {
        run(mode, (a) {
          t.down(1, const Offset(100, 400));
          t.down(2, const Offset(500, 400));
          t.move(1, const Offset(94, 416));
          t.move(2, const Offset(514, 416));
          t.move(1, const Offset(60, 420));
          t.move(2, const Offset(560, 420));
          t.up(1);
          t.up(2);
          expect(log.events, isNotEmpty);
          expect(log.events.every((e) => e.startsWith('pinch')), isTrue);
        });
      });

      test(
        'a scroll whose fingers breathe a little stays a scroll ($mode)',
        () {
          run(mode, (a) {
            t.down(1, const Offset(100, 400));
            t.down(2, const Offset(300, 400));
            t.move(1, const Offset(100, 440));
            t.move(2, const Offset(304, 440));
            t.move(1, const Offset(99, 480));
            t.move(2, const Offset(302, 480));
            t.up(1);
            t.up(2);
            expect(log.events, isNotEmpty);
            expect(log.events.every((e) => e.startsWith('scroll')), isTrue);
          });
        },
      );

      test('a scroll that becomes a clear pinch zooms ($mode)', () {
        run(mode, (a) {
          t.down(1, const Offset(200, 400));
          t.down(2, const Offset(300, 400));
          t.move(1, const Offset(200, 440));
          t.move(2, const Offset(300, 440));
          t.move(1, const Offset(150, 440));
          t.move(2, const Offset(350, 440));
          t.up(1);
          t.up(2);
          expect(log.events.first, startsWith('scroll'));
          expect(log.events.last, 'pinch out');
        });
      });

      test('three-finger tap ($mode)', () {
        run(mode, (a) {
          t.down(1, const Offset(100, 100));
          t.down(2, const Offset(140, 100));
          t.down(3, const Offset(180, 100));
          a.elapse(ms * 120);
          t.up(1);
          t.up(2);
          t.up(3);
          expect(log.events, <String>['three']);
        });
      });

      test(
        'lifting one finger of a scroll does not move the pointer ($mode)',
        () {
          run(mode, (a) {
            t.down(1, const Offset(100, 100));
            t.down(2, const Offset(140, 100));
            t.move(1, const Offset(100, 140));
            t.move(2, const Offset(140, 140));
            t.up(2);
            final before = log.events.length;
            t.move(1, const Offset(200, 300));
            t.up(1);
            expect(log.events.length, before);
          });
        },
      );

      test('a canceled drag still releases the button ($mode)', () {
        run(mode, (a) {
          t.down(1, const Offset(10, 10));
          a.elapse(ms * 500);
          t.move(1, const Offset(60, 10));
          t.cancel(1);
          final presses = log.events.where((e) => e == 'press 0').length;
          final releases = log.events.where((e) => e == 'release 0').length;
          expect(releases, presses);
        });
      });
    }
  });
}
