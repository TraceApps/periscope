import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/input/key_pacer.dart';

void main() {
  const ms = Duration(milliseconds: 1);

  test('a tap holds the key, and the first event goes at once', () {
    fakeAsync((async) {
      final log = <String>[];
      final pacer = KeyPacer();
      pacer.tap(() => log.add('e down'), () => log.add('e up'));
      expect(log, <String>['e down']);
      async.elapse(ms * 44);
      expect(log, <String>['e down'], reason: 'still held');
      async.elapse(ms * 1);
      expect(log, <String>['e down', 'e up']);
    });
  });

  // "Welcome" typed faster than the pacer sends: every press still comes
  // after the previous release, never alongside it.
  test('a burst keeps its order and its spacing', () {
    fakeAsync((async) {
      final sent = <(String, Duration)>[];
      final pacer = KeyPacer();
      for (final c in 'Wel'.split('')) {
        pacer.tap(
          () => sent.add(('$c down', async.elapsed)),
          () => sent.add(('$c up', async.elapsed)),
        );
      }
      async.elapse(const Duration(seconds: 1));
      expect(sent.map((e) => e.$1), <String>[
        'W down',
        'W up',
        'e down',
        'e up',
        'l down',
        'l up',
      ]);
      for (var i = 1; i < sent.length; i++) {
        final gap = sent[i].$2 - sent[i - 1].$2;
        expect(gap, greaterThanOrEqualTo(pacer.spacing), reason: sent[i].$1);
      }
    });
  });

  test('a modifier is released after the key it modifies', () {
    fakeAsync((async) {
      final log = <String>[];
      final pacer = KeyPacer();
      pacer.add(() => log.add('ctrl down'));
      pacer.tap(() => log.add('c down'), () => log.add('c up'));
      pacer.add(() => log.add('ctrl up'));
      async.elapse(const Duration(seconds: 1));
      expect(log, <String>['ctrl down', 'c down', 'c up', 'ctrl up']);
    });
  });

  test('cancel drops what is still waiting', () {
    fakeAsync((async) {
      final log = <String>[];
      final pacer = KeyPacer();
      pacer.tap(() => log.add('down'), () => log.add('up'));
      pacer.cancel();
      async.elapse(const Duration(seconds: 1));
      expect(log, <String>['down']);
    });
  });

  // The safety net for a release that overtook its press on the desktop:
  // a second release, later, off the queue so typing is not slowed.
  test('a tap releases its key again a while after', () {
    fakeAsync((async) {
      final log = <(String, Duration)>[];
      final pacer = KeyPacer();
      pacer.tap(
        () => log.add(('e down', async.elapsed)),
        () => log.add(('e up', async.elapsed)),
        again: () => log.add(('e up again', async.elapsed)),
      );
      pacer.tap(
        () => log.add(('l down', async.elapsed)),
        () => log.add(('l up', async.elapsed)),
      );
      async.elapse(const Duration(seconds: 1));
      expect(log.map((e) => e.$1), <String>[
        'e down',
        'e up',
        'l down',
        'l up',
        'e up again',
      ]);
      final up = log.firstWhere((e) => e.$1 == 'e up').$2;
      final again = log.firstWhere((e) => e.$1 == 'e up again').$2;
      expect(again - up, pacer.againAfter);
    });
  });
}
