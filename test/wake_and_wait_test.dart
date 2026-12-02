import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/wake/wake_and_wait.dart';
import 'package:periscope/features/wake/wake_service.dart';

const _ok = WakeResult(targets: <String>['198.51.100.255:9'], arpCaveat: true);

void main() {
  List<WakeProgress> collect(
    FakeAsync async,
    WakeAndWait w, {
    Duration runFor = const Duration(minutes: 3),
  }) {
    final events = <WakeProgress>[];
    w.run().listen(events.add);
    async.elapse(runFor);
    return events;
  }

  test('reports up as soon as the service answers', () {
    fakeAsync((async) {
      var polls = 0;
      final w = WakeAndWait(
        sendPacket: () async => _ok,
        isUp: () async => ++polls >= 3,
      );
      final events = collect(async, w);
      expect(events.last, isA<WakeUp>());
      expect(polls, 3);
    });
  });

  test('re-sends the packet while waiting', () {
    fakeAsync((async) {
      var sends = 0;
      final w = WakeAndWait(
        sendPacket: () async {
          sends++;
          return _ok;
        },
        isUp: () async => false,
        timeout: const Duration(seconds: 61),
      );
      final events = collect(async, w);
      expect(events.last, isA<WakeTimedOut>());
      // One at the start, then again at the first poll 15 seconds or more
      // after the last: 0s, 16s, 32s and 48s.
      expect(sends, 4);
      expect((events.last as WakeTimedOut).arpCaveat, isTrue);
    });
  });

  test('a packet that cannot be sent fails at once', () {
    fakeAsync((async) {
      var polled = false;
      final w = WakeAndWait(
        sendPacket: () async => const WakeResult(
          targets: <String>[],
          arpCaveat: false,
          error: 'no route',
        ),
        isUp: () async {
          polled = true;
          return false;
        },
      );
      final events = collect(async, w);
      expect(events.single, isA<WakeFailed>());
      // Asked once whether it's up anyway, and it isn't.
      expect(polled, isTrue);
    });
  });

  test('a packet that cannot be sent to one already up is awake', () {
    fakeAsync((async) {
      final w = WakeAndWait(
        sendPacket: () async => const WakeResult(
          targets: <String>[],
          arpCaveat: false,
          error: 'Desk is already on.',
        ),
        isUp: () async => true,
      );
      final events = collect(async, w);
      expect(events.single, isA<WakeUp>());
    });
  });

  test('stops polling when the listener cancels', () {
    fakeAsync((async) {
      var polls = 0;
      final w = WakeAndWait(
        sendPacket: () async => _ok,
        isUp: () async {
          polls++;
          return false;
        },
      );
      final sub = w.run().listen((_) {});
      async.elapse(const Duration(seconds: 5));
      unawaited(sub.cancel());
      final at = polls;
      async.elapse(const Duration(minutes: 1));
      // A poll already under way when the listener left may finish; no new
      // one starts after it.
      expect(polls, lessThanOrEqualTo(at + 1));
    });
  });
}
