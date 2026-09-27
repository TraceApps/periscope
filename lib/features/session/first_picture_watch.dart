import 'dart:async';

/// Watches a signed-in session for its first picture, and retries it once
/// if none comes.
///
/// Sometimes krdp signs a session in and never sends it anything, and
/// cancelling and connecting again always works. The session nudges the
/// server and asks it to restart the picture first (periscope-rdp); if even
/// that brings nothing, this does the reconnect the user would. Once only
/// until a picture arrives, so a server that never draws for this client
/// isn't dialled forever.
class FirstPictureWatch {
  FirstPictureWatch({this.wait = const Duration(seconds: 10)});

  final Duration wait;

  Timer? _timer;
  bool _retried = false;

  /// Signed in: [onStuck] runs if no picture follows within [wait], unless
  /// this watch has already retried once without a picture since.
  void signedIn(void Function() onStuck) {
    _timer?.cancel();
    if (_retried) return;
    _timer = Timer(wait, () {
      _timer = null;
      _retried = true;
      onStuck();
    });
  }

  /// The picture came: nothing to retry, and the next stall may retry again.
  void picture() {
    _timer?.cancel();
    _timer = null;
    _retried = false;
  }

  /// The session went away; nothing is waiting any more.
  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() => cancel();
}
