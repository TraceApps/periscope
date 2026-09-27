import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/first_picture_watch.dart';

void main() {
  const wait = Duration(seconds: 10);

  testWidgets('a session with no picture is retried once, not forever', (
    t,
  ) async {
    final watch = FirstPictureWatch(wait: wait);
    var retries = 0;
    watch.signedIn(() => retries++);
    await t.pump(wait - const Duration(seconds: 1));
    expect(retries, 0);
    await t.pump(const Duration(seconds: 1));
    expect(retries, 1);

    // The retry signs in and is stuck too: left to the user this time.
    watch.signedIn(() => retries++);
    await t.pump(wait * 2);
    expect(retries, 1);
    watch.dispose();
  });

  testWidgets('a picture in time means no retry, and re-arms it', (t) async {
    final watch = FirstPictureWatch(wait: wait);
    var retries = 0;
    watch.signedIn(() => retries++);
    await t.pump(const Duration(seconds: 3));
    watch.picture();
    await t.pump(wait * 2);
    expect(retries, 0);

    // A later reconnect that stalls may be retried once again.
    watch.signedIn(() => retries++);
    await t.pump(wait);
    expect(retries, 1);
    watch.dispose();
  });

  testWidgets('a session that goes away is not retried', (t) async {
    final watch = FirstPictureWatch(wait: wait);
    var retries = 0;
    watch.signedIn(() => retries++);
    watch.cancel();
    await t.pump(wait * 2);
    expect(retries, 0);
    watch.dispose();
  });
}
