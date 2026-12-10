import 'package:flutter/widgets.dart';

import '../../core/theme/ps_icons.g.dart';
import 'sftp_browser.dart';

/// A folder's rows, as every file browser shows them: the web console's
/// (web/src/lib/file-rows.js) and the browser viewer's (its `<file-rows>`
/// block) are the same rules, held to the same cases
/// (design/file-rows-cases.json, test/file_rows_test.dart).

/// The columns a folder can be sorted by.
enum FileSortKey { name, size, modified }

/// A folder's order: a column, A to Z (or smallest, oldest) or the other
/// way round.
@immutable
class FileSort {
  const FileSort(this.key, {this.ascending = true});

  /// Names A to Z, folders first.
  static const FileSort byName = FileSort(FileSortKey.name);

  final FileSortKey key;
  final bool ascending;

  /// As it's kept ("size:desc"); anything else is by name, A to Z.
  static FileSort parse(String? text) {
    final parts = (text ?? '').split(':');
    final key = FileSortKey.values
        .where((k) => k.name == parts.first)
        .firstOrNull;
    if (key == null || parts.length != 2) return byName;
    return switch (parts[1]) {
      'asc' => FileSort(key),
      'desc' => FileSort(key, ascending: false),
      _ => byName,
    };
  }

  String get text => '${key.name}:${ascending ? 'asc' : 'desc'}';

  /// After [column]'s header is clicked: turned around when it's the one
  /// sorted already, else that column the way people look at it first
  /// (names A to Z, the biggest and the newest first).
  FileSort next(FileSortKey column) => column == key
      ? FileSort(key, ascending: !ascending)
      : FileSort(column, ascending: column == FileSortKey.name);

  @override
  bool operator ==(Object other) =>
      other is FileSort && other.key == key && other.ascending == ascending;

  @override
  int get hashCode => Object.hash(key, ascending);
}

int _byName(RemoteEntry a, RemoteEntry b) {
  final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
  return c != 0 ? c : a.name.compareTo(b.name);
}

/// [entries] in [sort]'s order: folders first, ties by name A to Z. A
/// folder has no size, so by size folders go by name.
List<RemoteEntry> sortRows(List<RemoteEntry> entries, FileSort sort) {
  final flip = sort.ascending ? 1 : -1;
  num? value(RemoteEntry e) => switch (sort.key) {
    FileSortKey.name => null,
    FileSortKey.size => e.isDirectory ? null : (e.size ?? 0),
    FileSortKey.modified =>
      e.modified?.millisecondsSinceEpoch ?? double.negativeInfinity,
  };
  return <RemoteEntry>[...entries]..sort((a, b) {
    if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
    if (sort.key == FileSortKey.name) return flip * _byName(a, b);
    final va = value(a), vb = value(b);
    if (va == null || vb == null || va == vb) return _byName(a, b);
    return flip * (va < vb ? -1 : 1);
  });
}

/// The icon's name (Phosphor's, as the web console and the viewer name
/// it) for a file named [name].
String fileIconName(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'png' || 'jpg' || 'jpeg' || 'gif' || 'webp' || 'svg' => 'file-image',
    'mp4' || 'mkv' || 'mov' || 'webm' => 'file-video',
    'mp3' || 'flac' || 'ogg' || 'wav' || 'm4a' => 'music-note',
    'zip' || 'gz' || 'xz' || 'zst' || 'tar' || '7z' => 'file-zip',
    'sh' || 'py' || 'rs' || 'dart' || 'js' || 'ts' || 'c' || 'go' => 'code',
    'pdf' => 'file-pdf',
    _ => 'file',
  };
}

/// The icon for a file named [name].
IconData fileIcon(String name) => switch (fileIconName(name)) {
  'file-image' => PsIcons.fileImage,
  'file-video' => PsIcons.fileVideo,
  'music-note' => PsIcons.musicNote,
  'file-zip' => PsIcons.fileZip,
  'code' => PsIcons.code,
  'file-pdf' => PsIcons.filePdf,
  _ => PsIcons.file,
};

/// One step of a path: what it says and the folder it opens.
typedef Crumb = ({String label, String to});

/// A path as steps back to the top, each opening its folder: "/" then each
/// folder, or a Windows drive ("C:") then each folder, joined with [sep].
({String sep, List<Crumb> crumbs}) crumbsOf(String path) {
  // A Windows computer's by its shape alone (a drive first, or a network
  // share's \\): a backslash in a Linux folder's name is part of the name.
  final share = path.startsWith(r'\\');
  final windows = share || RegExp(r'^[A-Za-z]:').hasMatch(path);
  final sep = windows ? r'\' : '/';
  final parts = path
      .split(windows ? RegExp(r'[\\/]+') : RegExp('/+'))
      .where((p) => p.isNotEmpty)
      .toList();
  // A share's first step is the server and the share together.
  if (share && parts.isNotEmpty) {
    final top = parts.take(2).join(r'\');
    parts.replaceRange(0, parts.length < 2 ? parts.length : 2, ['\\\\$top']);
  }
  final crumbs = <Crumb>[if (!windows) (label: '/', to: '/')];
  var at = windows ? '' : '/';
  var i = 0;
  for (final p in parts) {
    at = windows && i == 0
        ? '$p\\'
        : at.endsWith(sep)
        ? '$at$p'
        : '$at$sep$p';
    crumbs.add((label: p, to: at));
    i++;
  }
  return (sep: sep, crumbs: crumbs);
}

/// A row's details on one line, as a phone shows them under the name:
/// "3.0 MB · 5 min ago", a folder's time alone.
String rowMeta(
  RemoteEntry e, {
  required String Function(int) bytes,
  required String Function(DateTime) ago,
}) => <String>[
  if (!e.isDirectory && e.size != null) bytes(e.size!),
  if (e.modified != null) ago(e.modified!),
].join(' · ');
