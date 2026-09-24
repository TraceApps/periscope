import 'dart:convert';
import 'dart:io';

/// One of the app's JSON files, written safely.
///
/// Writes go to a temporary file that is then renamed over the real one, so
/// a crash mid-write never leaves half a file. They also run one at a time:
/// two overlapping writes (a slider being dragged, say) would otherwise
/// share the temporary file and could rename a mix of both into place.
class JsonFile {
  JsonFile(this._locate);

  final Future<File> Function() _locate;
  Future<void> _queue = Future<void>.value();

  /// The decoded contents, or null when there is no file yet. Throws when
  /// the file exists but cannot be read, so the caller can [setAside] it.
  Future<Object?> read() async {
    final file = await _locate();
    if (!file.existsSync()) return null;
    return jsonDecode(await file.readAsString());
  }

  /// Writes what [snapshot] returns at the moment the write runs, after any
  /// write already under way, so the file always ends up with the latest.
  Future<void> write(Object? Function() snapshot) {
    final next = _queue.then((_) async {
      final file = await _locate();
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        const JsonEncoder.withIndent('  ').convert(snapshot()),
        flush: true,
      );
      await tmp.rename(file.path);
    });
    // A failed write must not wedge every later one.
    _queue = next.catchError((Object _) {});
    return next;
  }

  /// Moves an unreadable file out of the way, keeping it beside the
  /// original, so the next write cannot destroy what might be recovered
  /// from it by hand.
  Future<void> setAside() async {
    try {
      final file = await _locate();
      if (!file.existsSync()) return;
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      await file.rename('${file.path}.unreadable-$stamp');
    } catch (_) {
      // Nothing more can be done; the caller carries on with defaults.
    }
  }
}
