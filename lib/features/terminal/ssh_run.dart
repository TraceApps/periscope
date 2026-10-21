import 'dart:async';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

/// A command's output over SSH, given up on after a while.
extension RunWithin on SSHClient {
  /// [command]'s output, or an error (a TimeoutException after [limit]).
  /// Run in a zone of its own, so an error dartssh2 raises outside the
  /// future it returns (sending the request on a connection that went
  /// while asking, as when a session drops) comes back here rather than
  /// being left unhandled.
  Future<Uint8List> runWithin(String command, Duration limit) {
    final done = Completer<Uint8List>();
    void fail(Object e, StackTrace s) {
      if (!done.isCompleted) done.completeError(e, s);
    }

    runZonedGuarded(() {
      run(command).timeout(limit).then((out) {
        if (!done.isCompleted) done.complete(out);
      }, onError: fail);
    }, fail);
    return done.future;
  }
}
