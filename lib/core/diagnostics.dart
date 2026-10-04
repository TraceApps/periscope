import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

/// The log for troubleshooting, kept as the agent keeps its own: one log for
/// each session (from the first tab opened until [grace] after the last one
/// closed, so a reconnect is the same session) and one for the time between
/// sessions, each at most [most] bytes (past that its start and its newest
/// lines are kept, with a line saying how many were dropped between them),
/// and a line said again straight after itself counted rather than written
/// again. The newest [keptSessions] sessions and [keptRuns] runs are kept
/// on this device, [keptBytes] at most, so a session that ended with the
/// app is still there to copy. With Diagnostic Logging on (Settings >
/// About > Diagnostics) it collects app logs, uncaught errors and the Rust
/// core's detailed lines, including each step of a connection, so a
/// connection that stalls can be read from a real log instead of guessed
/// from a description. Off, nothing is recorded.
///
/// Nothing recorded here carries a password: the Rust core drops any line
/// that could hold one before it gets this far.
class Diagnostics {
  Diagnostics._();
  static final Diagnostics instance = Diagnostics._();

  /// One log at most: small enough to hand to a person or a language model
  /// whole, as the agent's.
  static const int most = 256 * 1024;
  static const int _head = 64 * 1024;
  static const int _markerRoom = 160;
  static const int keptSessions = 20;
  static const int keptRuns = 10;
  static const int keptBytes = 5 * 1024 * 1024;
  static const Duration grace = Duration(seconds: 30);

  /// Mirrors the `diagnosticLogging` setting. [add] does nothing until it is
  /// on, so the global hooks can call it unconditionally.
  bool enabled = false;

  Directory? _dir;
  _Log? _run;
  _Log? _session;
  Timer? _flush;
  Timer? _ending;
  List<String> _open = const <String>[];

  /// Where the logs are kept (the app's support folder, `logs`); without
  /// one (a test), they're kept in memory only.
  void keepIn(Directory dir) {
    _dir = dir;
    try {
      dir.createSync(recursive: true);
    } catch (_) {
      _dir = null;
    }
  }

  void add(String source, String message) {
    if (!enabled) return;
    final now = DateTime.now();
    // Turned on with tabs already open: their session starts now.
    if (_session == null && _open.isNotEmpty) sessionsOpen(_open);
    final log = _session ?? (_run ??= _newLog('agent', now));
    log.note('[$source] $message', now);
    _soon();
  }

  /// Written down a moment later, once for everything since (no timer runs
  /// while nothing is being logged).
  void _soon() {
    _flush ??= Timer(const Duration(seconds: 2), () {
      _flush = null;
      unawaited(flush());
    });
  }

  /// The tabs open now, by name: the first one starts a session's log, and
  /// with none for [grace] it ends.
  void sessionsOpen(List<String> names) {
    final had = _open.isNotEmpty;
    _open = List<String>.of(names);
    if (names.isNotEmpty) {
      _ending?.cancel();
      _ending = null;
      if (enabled && _session == null) {
        final now = DateTime.now();
        final log = _newLog('session', now);
        (_run ??= _newLog(
          'agent',
          now,
        )).note('(a session starts: its log is ${log.id})', now);
        _session = log;
        _prune();
      }
      final session = _session;
      if (session != null) {
        for (final n in names) {
          if (!session.names.contains(n) && session.names.length < 8) {
            session.names.add(n);
            session.dirty = true;
          }
        }
      }
    } else if (had) {
      _ending?.cancel();
      _ending = Timer(grace, endSession);
    }
  }

  /// The open session's log ends (after [grace] with no tabs open).
  void endSession() {
    _ending?.cancel();
    _ending = null;
    final log = _session;
    if (log == null) return;
    final now = DateTime.now();
    log
      ..note('(the session ends)', now)
      ..ended = now;
    unawaited(_write(log));
    _session = null;
    _run?.note('(the session ends: ${log.id}, ${log.lines} lines)', now);
    _soon();
  }

  _Log _newLog(String kind, DateTime now) {
    final base =
        '${now.year.toString().padLeft(4, '0')}-${_two(now.month)}-'
        '${_two(now.day)}-${_two(now.hour)}${_two(now.minute)}'
        '${_two(now.second)}-$kind';
    var id = base;
    var n = 2;
    while (_known(id)) {
      id = '$base-${n++}';
    }
    return _Log(id, kind, now);
  }

  bool _known(String id) =>
      _run?.id == id ||
      _session?.id == id ||
      (_dir != null && File(_path('$id.log')).existsSync());

  String _path(String name) => '${_dir!.path}${Platform.pathSeparator}$name';

  /// Writes down what's waiting; done when it's written.
  Future<void> flush() {
    for (final log in <_Log?>[_run, _session]) {
      if (log != null && log.dirty) unawaited(_write(log));
    }
    return _writing;
  }

  /// The writes, one after another (off the UI thread's way: each is
  /// awaited, not done in one go).
  Future<void> _writing = Future<void>.value();

  Future<void> _write(_Log log) {
    log.dirty = false;
    final dir = _dir;
    if (dir == null) return _writing;
    final (text, meta) = (log.render(), jsonEncode(log.meta()));
    final (path, metaPath) = (_path('${log.id}.log'), _path('${log.id}.json'));
    return _writing = _writing.then((_) async {
      try {
        await File(path).writeAsString(text);
        await File(metaPath).writeAsString(meta);
      } catch (_) {}
    });
  }

  /// The logs kept, newest first (the session being written first).
  List<DiagnosticLog> get logs {
    final live = <_Log?>[_session, _run].whereType<_Log>().toList();
    final all = <DiagnosticLog>[for (final l in live) l.info()];
    final dir = _dir;
    if (dir != null) {
      try {
        for (final f in dir.listSync().whereType<File>()) {
          final name = f.uri.pathSegments.last;
          if (!name.endsWith('.json')) continue;
          final id = name.substring(0, name.length - 5);
          if (live.any((l) => l.id == id)) continue;
          if (!File(_path('$id.log')).existsSync()) continue;
          try {
            final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
            // Not this run's: ended, if only when it was last written (the
            // app closed with it open).
            j['ended'] ??=
                File(_path('$id.log'))
                    .lastModifiedSync()
                    .millisecondsSinceEpoch ~/
                1000;
            all.add(DiagnosticLog.fromJson(j));
          } catch (_) {}
        }
      } catch (_) {}
    }
    all.sort((a, b) {
      if (a.live != b.live) return a.live ? -1 : 1;
      return b.started.compareTo(a.started);
    });
    return all;
  }

  bool get isEmpty => logs.isEmpty;

  /// One log's text, by its id from [logs].
  String? read(String id) {
    for (final l in <_Log?>[_session, _run]) {
      if (l != null && l.id == id) return l.render();
    }
    if (_dir == null || !RegExp(r'^[A-Za-z0-9-]{1,64}$').hasMatch(id)) {
      return null;
    }
    try {
      return File(_path('$id.log')).readAsStringSync();
    } catch (_) {
      return null;
    }
  }

  /// Every log gone, from memory and this device.
  void clear() {
    _run = null;
    _session = null;
    final dir = _dir;
    if (dir == null) return;
    try {
      for (final f in dir.listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        if (name.endsWith('.log') || name.endsWith('.json')) f.deleteSync();
      }
    } catch (_) {}
  }

  /// The newest [keptSessions] sessions and [keptRuns] runs, no more than
  /// [keptBytes] of them; the live ones always.
  void _prune() {
    final dir = _dir;
    if (dir == null) return;
    final live = <String?>{_run?.id, _session?.id};
    try {
      final files =
          dir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.log'))
              .toList()
            ..sort((a, b) => b.path.compareTo(a.path));
      var sessions = 0, runs = 0, bytes = 0;
      for (final f in files) {
        final name = f.uri.pathSegments.last;
        final id = name.substring(0, name.length - 4);
        if (live.contains(id)) {
          bytes += most;
          continue;
        }
        final session = id.contains('-session');
        final count = session ? ++sessions : ++runs;
        bytes += f.lengthSync();
        if (count > (session ? keptSessions : keptRuns) || bytes > keptBytes) {
          f.deleteSync();
          final meta = File(_path('$id.json'));
          if (meta.existsSync()) meta.deleteSync();
        }
      }
    } catch (_) {}
  }

  /// A shareable report: what it ran on, the caller's [header] entries, then
  /// the log [id] (the newest when none is named).
  String report(Map<String, Object?> header, {String? id}) {
    final which = id ?? logs.firstOrNull?.id;
    final text = which == null ? '' : read(which) ?? '';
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
      ..writeln('--- Log ${which ?? ''} ---')
      ..write(text);
    return b.toString();
  }

  /// Back to nothing, for a test.
  void reset() {
    _writing = Future<void>.value();
    _flush?.cancel();
    _ending?.cancel();
    _flush = null;
    _ending = null;
    _run = null;
    _session = null;
    _open = const <String>[];
    _dir = null;
    enabled = false;
  }
}

String _two(int n) => n.toString().padLeft(2, '0');

/// One of the logs kept, as listed.
class DiagnosticLog {
  const DiagnosticLog({
    required this.id,
    required this.kind,
    required this.started,
    this.ended,
    this.names = const <String>[],
    this.bytes = 0,
  });

  factory DiagnosticLog.fromJson(Map<String, dynamic> j) => DiagnosticLog(
    id: j['id'] as String? ?? '',
    kind: j['kind'] as String? ?? 'agent',
    started: DateTime.fromMillisecondsSinceEpoch(
      ((j['started'] as num?)?.toInt() ?? 0) * 1000,
    ),
    ended: (j['ended'] as num?) == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            (j['ended'] as num).toInt() * 1000,
          ),
    names: (j['viewers'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<String>()
        .toList(),
    bytes: (j['bytes'] as num?)?.toInt() ?? 0,
  );

  final String id;

  /// "session", or "agent" for the time between sessions (the agent's word,
  /// so the two read the same).
  final String kind;
  final DateTime started;

  /// None while it's being written.
  final DateTime? ended;

  /// The hosts the session had open.
  final List<String> names;
  final int bytes;

  bool get live => ended == null && kind == 'session';
}

class _Log {
  _Log(this.id, this.kind, this.started) {
    _push(
      'Periscope ${kind == 'session' ? 'session' : 'app'} log, started '
      '${started.toIso8601String().substring(0, 19).replaceFirst('T', ' ')}\n',
    );
  }

  final String id;
  final String kind;
  final DateTime started;
  DateTime? ended;
  final List<String> names = <String>[];

  final StringBuffer _headText = StringBuffer();
  int _headBytes = 0;
  bool _headFull = false;
  final Queue<String> _tail = Queue<String>();
  int _tailLen = 0;
  int dropped = 0;
  int lines = 0;
  bool dirty = true;

  String? _last;
  int _more = 0;
  String _lastAt = '';
  int _day = 0;

  void note(String text, DateTime at) {
    final time =
        '${_two(at.hour)}:${_two(at.minute)}:${_two(at.second)}.'
        '${at.millisecond.toString().padLeft(3, '0')}';
    if (text == _last) {
      _more++;
      _lastAt = time;
      return;
    }
    _settle();
    final day = at.year * 400 + at.month * 32 + at.day;
    if (_day != 0 && day != _day) {
      _push('--- ${at.year}-${_two(at.month)}-${_two(at.day)} ---\n');
    }
    _day = day;
    final b = StringBuffer();
    for (final part in text.split('\n')) {
      b.write('$time $part\n');
    }
    _push(b.toString());
    _last = text;
  }

  void _settle() {
    if (_more == 0) return;
    _push(_repeat());
    _more = 0;
  }

  String _repeat() =>
      '$_lastAt (the line before, $_more more time${_more == 1 ? '' : 's'})\n';

  /// A line's size in bytes, as written (UTF-8).
  static int _size(String line) {
    for (final c in line.codeUnits) {
      if (c > 0x7f) return utf8.encode(line).length;
    }
    return line.length;
  }

  void _push(String line) {
    lines++;
    dirty = true;
    final size = _size(line);
    if (!_headFull) {
      if (_headBytes + size <= Diagnostics._head) {
        _headText.write(line);
        _headBytes += size;
        return;
      }
      _headFull = true;
    }
    final room = Diagnostics.most - _headBytes - Diagnostics._markerRoom;
    _tail.add(line);
    _tailLen += size;
    while (_tailLen > room && _tail.isNotEmpty) {
      _tailLen -= _size(_tail.removeFirst());
      dropped++;
    }
  }

  String render() {
    final b = StringBuffer()..write(_headText);
    if (dropped > 0) {
      b.write(
        '... $dropped line${dropped == 1 ? '' : 's'} dropped here, to keep '
        'this log under ${Diagnostics.most ~/ 1024} KB ...\n',
      );
    }
    _tail.forEach(b.write);
    if (_more > 0) b.write(_repeat());
    return b.toString();
  }

  int get bytes => _headBytes + _tailLen;

  Map<String, Object?> meta() => <String, Object?>{
    'id': id,
    'kind': kind,
    'started': started.millisecondsSinceEpoch ~/ 1000,
    'ended': ended == null ? null : ended!.millisecondsSinceEpoch ~/ 1000,
    'viewers': names,
    'bytes': bytes,
    'lines': lines,
    'dropped': dropped,
  };

  DiagnosticLog info() => DiagnosticLog(
    id: id,
    kind: kind,
    started: started,
    ended: ended,
    names: List<String>.of(names),
    bytes: bytes,
  );
}
