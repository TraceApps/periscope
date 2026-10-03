import 'dart:async';

import 'package:clock/clock.dart';

import 'wake_service.dart';

/// Where a wake (and the wait for the machine) has got to.
sealed class WakeProgress {
  const WakeProgress(this.elapsed);

  final Duration elapsed;
}

/// Packets have gone out and the host has not answered yet.
class WakeWaiting extends WakeProgress {
  const WakeWaiting(
    super.elapsed, {
    required this.packetsSent,
    required this.last,
  });

  final int packetsSent;
  final WakeResult last;
}

/// The host's service port accepted a connection.
class WakeUp extends WakeProgress {
  const WakeUp(super.elapsed);
}

/// Waited the full time without an answer.
class WakeTimedOut extends WakeProgress {
  const WakeTimedOut(super.elapsed, {required this.arpCaveat});

  final bool arpCaveat;
}

/// The packet could not be sent at all.
class WakeFailed extends WakeProgress {
  const WakeFailed(super.elapsed, this.error);

  final Object error;
}

/// Wakes a host and waits until its service answers.
///
/// Waiting for the service port, not a ping, because a machine can answer
/// ping seconds into resume while the desktop session behind it takes much
/// longer, and connecting in between fails in a way that looks like a bad
/// password. The packet is re-sent periodically: the first one is often lost
/// while a switch port or a router's ARP entry is still settling.
class WakeAndWait {
  WakeAndWait({
    required this.sendPacket,
    required this.isUp,
    this.pollEvery = const Duration(seconds: 2),
    this.resendEvery = const Duration(seconds: 15),
    this.timeout = const Duration(minutes: 2),
  });

  final Future<WakeResult> Function() sendPacket;
  final Future<bool> Function() isUp;
  final Duration pollEvery;
  final Duration resendEvery;
  final Duration timeout;

  Stream<WakeProgress> run() async* {
    // From package:clock so tests can run the whole wait in fake time.
    final watch = clock.stopwatch()..start();
    var sent = 0;
    var lastSend = Duration.zero;
    var caveat = false;

    Future<WakeResult> send() async {
      final result = await sendPacket();
      // Counted only when it went out (a resend can fail, and the wait
      // goes on).
      if (result.sent) sent++;
      lastSend = watch.elapsed;
      caveat = caveat || result.arpCaveat;
      return result;
    }

    var last = await send();
    if (!last.sent) {
      yield WakeFailed(
        watch.elapsed,
        last.error ?? 'no route to send the packet',
      );
      return;
    }
    yield WakeWaiting(watch.elapsed, packetsSent: sent, last: last);

    while (watch.elapsed < timeout) {
      await Future<void>.delayed(pollEvery);
      if (await isUp()) {
        yield WakeUp(watch.elapsed);
        return;
      }
      if (watch.elapsed - lastSend >= resendEvery) {
        final again = await send();
        if (again.sent) last = again;
      }
      yield WakeWaiting(watch.elapsed, packetsSent: sent, last: last);
    }
    yield WakeTimedOut(watch.elapsed, arpCaveat: caveat);
  }
}
