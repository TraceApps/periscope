import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'sftp_browser.dart';

/// This device's files, for the local side of the two-pane file browser.
///
/// On a computer that is the whole filesystem, starting in the home folder.
/// On a phone, Android keeps the rest of storage from apps without an "all
/// files" permission, so it is Periscope's own transfer folder, and [root]
/// stops it going above that; files come in and go out through the picker
/// and Downloads.
class LocalBrowser {
  LocalBrowser({required this.start, this.root});

  /// Where browsing starts.
  final String start;

  /// The highest folder it may go to, if limited.
  final String? root;

  bool isRoot(String path) =>
      root != null ? p.equals(path, root!) : p.dirname(path) == path;

  String parent(String path) => isRoot(path) ? path : p.dirname(path);

  String join(String dir, String name) => p.join(dir, name);

  /// Folders first, then files, alphabetical ignoring case, as in the remote
  /// pane. Entries that can't be read are left out.
  Future<List<RemoteEntry>> list(String path) async {
    final entries = <RemoteEntry>[];
    await for (final e in Directory(path).list(followLinks: false)) {
      final name = p.basename(e.path);
      try {
        final link = e is Link;
        final stat = await FileStat.stat(e.path); // follows links
        entries.add(
          RemoteEntry(
            name: name,
            path: e.path,
            isDirectory: stat.type == FileSystemEntityType.directory,
            isLink: link,
            size: stat.type == FileSystemEntityType.file ? stat.size : null,
            modified: stat.modified,
          ),
        );
      } catch (_) {}
    }
    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  Future<void> mkdir(String path) => Directory(path).create();

  /// Whether this device's files are one whatever their capitals (Windows
  /// and macOS); on Linux and Android `a.txt` and `A.txt` are two files.
  static bool get caseless => Platform.isWindows || Platform.isMacOS;

  /// Renames [from] to [to], never onto something already there (a plain
  /// rename would silently replace a file): [NameTaken] then. Where
  /// capitals don't tell names apart, a change of capitals only is a
  /// rename of the same thing.
  Future<void> rename(
    String from,
    String to, {
    @visibleForTesting bool? caseless,
  }) async {
    final same =
        (caseless ?? LocalBrowser.caseless) &&
        from.toLowerCase() == to.toLowerCase();
    if (!same &&
        await FileSystemEntity.type(to, followLinks: false) !=
            FileSystemEntityType.notFound) {
      throw const NameTaken();
    }
    final type = await FileSystemEntity.type(from, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(from).rename(to);
    } else {
      await File(from).rename(to);
    }
  }

  /// Removes a file, or a folder with everything in it. A link goes, not
  /// what it points to.
  Future<void> delete(RemoteEntry entry) async {
    if (entry.isLink) {
      await Link(entry.path).delete();
    } else if (entry.isDirectory) {
      await Directory(entry.path).delete(recursive: true);
    } else {
      await File(entry.path).delete();
    }
  }

  /// A name for [name] in [dir] that doesn't replace anything there:
  /// `name`, then `name (2)`, `name (3)`...
  static String freeName(String dir, String name) {
    final ext = p.extension(name);
    final stem = ext.isEmpty
        ? name
        : name.substring(0, name.length - ext.length);
    var candidate = name;
    for (
      var n = 2;
      FileSystemEntity.typeSync(p.join(dir, candidate)) !=
          FileSystemEntityType.notFound;
      n++
    ) {
      candidate = '$stem ($n)$ext';
    }
    return candidate;
  }
}

/// A rename onto a name something in the folder already has.
class NameTaken implements Exception {
  const NameTaken();
}
