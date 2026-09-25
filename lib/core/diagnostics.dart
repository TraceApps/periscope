import 'dart:collection';
import 'dart:io';

/// A ring buffer of log lines for troubleshooting, and the report built from
/// it. With Diagnostic Logging on (Settings > About > Diagnostics) it
/// collects app logs, uncaught errors and the Rust core's detailed lines,
/// including each step of a connection, so a connection that stalls can be
/// read from a real log instead of guessed from a description.
///
/// Nothing recorded here carries a password: the Rust core drops any line
/// that could hold one before it gets this far.
class Diagnostics {
  Diagnostics._();
  static final Diagnostics instance = Diagnostics._();

  static const int _max = 3000;
  final Queue<String> _lines = Queue<String>();

  /// Mirrors the `diagnosticLogging` setting. [add] does nothing until it is
  /// on, so the global hooks can call it unconditionally.
  bool enabled = false;

  void add(String source, String message) {
    if (!enabled) return;
    _lines.add('${DateTime.now().toIso8601String()} [$source] $message');
    while (_lines.length > _max) {
      _lines.removeFirst();
    }
  }

  bool get isEmpty => _lines.isEmpty;
  int get length => _lines.length;

  void clear() => _lines.clear();

  /// A shareable report: what it ran on, the caller's [header] entries, then
  /// the captured lines.
  String report(Map<String, Object?> header) {
    final b = StringBuffer()
      ..writeln('=== Periscope diagnostics ===')
      ..writeln('Captured: ${DateTime.now().toIso8601String()}')
      ..writeln(
        'Platform: ${Platform.operatingSystem} '
        '(${Platform.operatingSystemVersion})',
      );
    header.forEach((k, v) => b.writeln('$k: $v'));
    b
      ..writeln()
      ..writeln('--- Log (${_lines.length} lines) ---');
    for (final l in _lines) {
      b.writeln(l);
    }
    return b.toString();
  }
}
