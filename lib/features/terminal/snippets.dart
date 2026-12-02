import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/storage/json_file.dart';

/// A saved command, sent to a terminal with one tap.
@immutable
class Snippet {
  const Snippet({
    required this.id,
    required this.name,
    required this.command,
    this.run = true,
  });

  final String id;
  final String name;
  final String command;

  /// Presses Enter after it. Off leaves it at the prompt to finish or edit.
  final bool run;

  /// What goes to the terminal: the command, and a carriage return (what
  /// the Enter key sends) when it should run. Line breaks inside become
  /// returns too, so a multi-line snippet runs line by line.
  String get payload {
    final text = command.replaceAll('\r\n', '\n').replaceAll('\n', '\r');
    return run ? '$text\r' : text;
  }

  Snippet copyWith({String? name, String? command, bool? run}) => Snippet(
    id: id,
    name: name ?? this.name,
    command: command ?? this.command,
    run: run ?? this.run,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'command': command,
    'run': run,
  };

  static Snippet? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], name = json['name'], command = json['command'];
    if (id is! String || name is! String || command is! String) return null;
    return Snippet(
      id: id,
      name: name,
      command: command,
      run: json['run'] as bool? ?? true,
    );
  }
}

/// The snippets, kept as plain JSON beside the host list.
class SnippetStore extends ChangeNotifier {
  SnippetStore({@visibleForTesting this.directoryOverride});

  @visibleForTesting
  final Directory? directoryOverride;

  List<Snippet> _snippets = const <Snippet>[];
  List<Snippet> get snippets => _snippets;

  Future<File> _file() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}snippets.json');
  }

  late final JsonFile _json = JsonFile(_file);

  Future<void> load() async {
    try {
      final raw = await _json.read();
      _snippets = raw is List
          ? <Snippet>[for (final s in raw) ?Snippet.fromJson(s)]
          : const <Snippet>[];
    } catch (_) {
      _snippets = const <Snippet>[];
      await _json.setAside();
    }
    notifyListeners();
  }

  Future<void> _persist() =>
      _json.write(() => <Object?>[for (final s in _snippets) s.toJson()]);

  Future<Snippet> add(String name, String command, {bool run = true}) async {
    final s = Snippet(
      id: const Uuid().v4(),
      name: name.trim(),
      command: command,
      run: run,
    );
    _snippets = <Snippet>[..._snippets, s];
    notifyListeners();
    await _persist();
    return s;
  }

  Future<void> update(Snippet snippet) async {
    _snippets = <Snippet>[
      for (final s in _snippets) s.id == snippet.id ? snippet : s,
    ];
    notifyListeners();
    await _persist();
  }

  Future<void> remove(String id) async {
    _snippets = _snippets.where((s) => s.id != id).toList(growable: false);
    notifyListeners();
    await _persist();
  }

  /// Puts [snippet] back where it was ([index]) after a delete: Undo.
  Future<void> putBack(Snippet snippet, int index) async {
    if (_snippets.any((s) => s.id == snippet.id)) return;
    _snippets = List<Snippet>.of(_snippets)
      ..insert(index.clamp(0, _snippets.length), snippet);
    notifyListeners();
    await _persist();
  }

  /// Brings in snippets from a backup, replacing any with the same id.
  Future<void> restore(List<Snippet> incoming, {bool replace = false}) async {
    final byId = <String, Snippet>{for (final s in incoming) s.id: s};
    _snippets = replace
        ? List<Snippet>.of(incoming)
        : <Snippet>[
            for (final s in _snippets) byId.remove(s.id) ?? s,
            ...byId.values,
          ];
    notifyListeners();
    await _persist();
  }
}
