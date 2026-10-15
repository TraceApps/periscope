/// A file transfer the person can stop while it runs (Cancel in the
/// Transfers panel and in a session's notices, as in the browser).
class TransferCancel {
  bool _cancelled = false;
  final List<void Function()> _hooks = <void Function()>[];

  bool get cancelled => _cancelled;

  /// Stops it: whatever is waiting on the other end is told (see [onCancel]),
  /// and the transfer ends with [TransferCancelled] at its next step.
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final hook in List<void Function()>.of(_hooks)) {
      hook();
    }
    _hooks.clear();
  }

  /// Runs [hook] on [cancel] (at once if it's been cancelled already): how a
  /// transfer blocked waiting for the other end is woken.
  void onCancel(void Function() hook) {
    if (_cancelled) {
      hook();
    } else {
      _hooks.add(hook);
    }
  }

  /// Throws [TransferCancelled] once cancelled.
  void check() {
    if (_cancelled) throw const TransferCancelled();
  }
}

/// A transfer stopped by the person: not a failure, said as Canceled.
class TransferCancelled implements Exception {
  const TransferCancelled();

  @override
  String toString() => 'canceled';
}

/// A transfer stopped by the person at the other end (a phone being
/// helped): not a failure either, said as Stopped.
class TransferStoppedThere implements Exception {
  const TransferStoppedThere(this.message);

  /// What the other end said, for anywhere that shows the reason.
  final String message;

  @override
  String toString() => message;
}
