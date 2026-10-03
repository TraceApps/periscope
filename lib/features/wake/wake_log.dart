import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

/// What one wake did, line by line: the MAC and address it went to, the route
/// and why, a router's interfaces and the command run there, what the server
/// answered, each resend, and how it ended.
///
/// Every line goes to the diagnostics log as `WAKE <label>: <line>` (through
/// [debugPrint], which records it there while Diagnostic Logging is on), and
/// is kept here too, with the time into the wake, for the waking dialog's
/// Details.
class WakeLog extends ChangeNotifier {
  WakeLog(this.label);

  /// The machine's name, as the lines name it.
  final String label;

  final Stopwatch _watch = clock.stopwatch()..start();
  final List<String> _lines = <String>[];

  /// This wake's lines so far, each with its time into the wake ("0:15").
  List<String> get lines => List<String>.unmodifiable(_lines);

  void add(String message) {
    debugPrint('WAKE $label: $message');
    final e = _watch.elapsed;
    final at =
        '${e.inMinutes}:${e.inSeconds.remainder(60).toString().padLeft(2, '0')}';
    _lines.add('$at $message');
    notifyListeners();
  }

  /// Lines from elsewhere (the server's own, for its part of the wake),
  /// kept as they are.
  void addAll(Iterable<String> lines) {
    if (lines.isEmpty) return;
    for (final l in lines) {
      debugPrint('WAKE $label: [server] $l');
      _lines.add(l);
    }
    notifyListeners();
  }
}
