import 'dart:async';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

/// One item in a remote directory.
class RemoteEntry {
  const RemoteEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    required this.isLink,
    this.size,
    this.modified,
  });

  final String name;
  final String path;
  final bool isDirectory;
  final bool isLink;
  final int? size;
  final DateTime? modified;
}

/// A machine's files, however they're reached: over SSH ([SftpBrowser]) or
/// over a Periscope Agent session (AgentFiles).
abstract interface class RemoteFiles {
  /// Where browsing starts: the account's home folder.
  Future<String> home();

  /// Folders first, then files, each alphabetical ignoring case.
  Future<List<RemoteEntry>> list(String path);

  /// Writes [data] to [remotePath], replacing any file already there;
  /// [size] is its length, when known.
  Future<void> upload(
    Stream<Uint8List> data,
    String remotePath, {
    int? size,
    void Function(int bytes)? onProgress,
  });

  /// Streams [remotePath] into [sink]; the bytes it had.
  Future<int> download(
    String remotePath,
    StreamSink<List<int>> sink, {
    void Function(int bytes)? onProgress,
  });

  Future<void> mkdir(String path);

  Future<void> rename(String from, String to);

  /// Removes a file, or a folder with everything in it.
  Future<void> delete(RemoteEntry entry);
}

/// Folders first, then files, each alphabetical ignoring case, which is how
/// every file manager people know lays them out.
void sortEntries(List<RemoteEntry> entries) {
  entries.sort((a, b) {
    if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
}

/// File operations over SFTP, kept apart from the screen so they can be
/// tested against a real server.
class SftpBrowser implements RemoteFiles {
  SftpBrowser(this._sftp);

  final SftpClient _sftp;

  /// Where a session starts: the account's home directory.
  @override
  Future<String> home() => _sftp.absolute('.');

  // A Windows computer's paths come in three forms: `C:\Users`, `C:/Users`, and
  // `/C:/Users` (what Windows OpenSSH's SFTP gives), and a network share's is
  // `\\host\share`. They are told once, here, not on every rebuild.
  static final RegExp _driveFirst = RegExp(r'^([A-Za-z]:|\\\\)');
  static final RegExp _driveSlashFirst = RegExp(r'^/[A-Za-z]:(/|$)');
  static final RegExp _driveTop = RegExp(r'^/?[A-Za-z]:[\\/]?$');
  static final RegExp _driveOnly = RegExp(r'^/?[A-Za-z]:$');
  static final RegExp _shareTop = RegExp(r'^\\\\[^\\/]+([\\/][^\\/]+)?[\\/]?$');
  static final RegExp _separators = RegExp(r'[\\/]+$');
  static final RegExp _separator = RegExp(r'[\\/]');

  /// Whether [path] is a Windows computer's (a drive, or a network share).
  static bool isWindowsPath(String path) =>
      _driveFirst.hasMatch(path) || _driveSlashFirst.hasMatch(path);

  static String join(String dir, String name) {
    if (isWindowsPath(dir)) {
      final slash = dir.contains('\\') ? '\\' : '/';
      return dir.endsWith('\\') || dir.endsWith('/')
          ? '$dir$name'
          : '$dir$slash$name';
    }
    return dir.endsWith('/') ? '$dir$name' : '$dir/$name';
  }

  /// Whether there is nothing above [path]: `/`, a drive's top (`C:\`, `/C:/`),
  /// or a network share's (`\\host\share`).
  static bool isRoot(String path) =>
      path.isEmpty ||
      path == '/' ||
      _driveTop.hasMatch(path) ||
      _shareTop.hasMatch(path);

  /// Whether going up from [path] leads nowhere: a root, or a path this can't
  /// take above (an odd spelling), so back can always leave.
  static bool atTop(String path) => isRoot(path) || parent(path) == path;

  /// The directory above [path], or [path] itself at the root.
  static String parent(String path) {
    if (path.isEmpty) return '/';
    if (isRoot(path)) return path;
    if (isWindowsPath(path)) {
      final t = path.replaceFirst(_separators, '');
      final i = t.lastIndexOf(_separator);
      if (i < 0) return path;
      final up = t.substring(0, i);
      // A drive's folder goes up to the drive's top, in the same spelling.
      if (_driveOnly.hasMatch(up)) {
        return path.contains('\\') ? '$up\\' : '$up/';
      }
      return up.isEmpty || up == '\\' ? path : up;
    }
    final trimmed = path.endsWith('/')
        ? path.substring(0, path.length - 1)
        : path;
    final i = trimmed.lastIndexOf('/');
    return i <= 0 ? '/' : trimmed.substring(0, i);
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final names = await _sftp.listdir(path);
    final entries = <RemoteEntry>[
      for (final n in names)
        if (n.filename != '.' && n.filename != '..')
          RemoteEntry(
            name: n.filename,
            path: join(path, n.filename),
            isDirectory: n.attr.isDirectory,
            isLink: n.attr.mode?.type == SftpFileType.symbolicLink,
            size: n.attr.size,
            modified: n.attr.modifyTime == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(
                    n.attr.modifyTime! * 1000,
                  ),
          ),
    ];
    // A link to a directory lists as a link; follow it so it can be opened.
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      if (!e.isLink) continue;
      try {
        final target = await _sftp.stat(e.path);
        if (target.isDirectory) {
          entries[i] = RemoteEntry(
            name: e.name,
            path: e.path,
            isDirectory: true,
            isLink: true,
            size: e.size,
            modified: e.modified,
          );
        }
      } catch (_) {
        // A dangling link stays a file-like entry.
      }
    }
    sortEntries(entries);
    return entries;
  }

  @override
  Future<void> upload(
    Stream<Uint8List> data,
    String remotePath, {
    int? size,
    void Function(int bytes)? onProgress,
  }) async {
    final file = await _sftp.open(
      remotePath,
      mode:
          SftpFileOpenMode.create |
          SftpFileOpenMode.truncate |
          SftpFileOpenMode.write,
    );
    try {
      await file.write(data, onProgress: onProgress).done;
    } finally {
      await file.close();
    }
  }

  @override
  Future<int> download(
    String remotePath,
    StreamSink<List<int>> sink, {
    void Function(int bytes)? onProgress,
  }) => _sftp.download(remotePath, sink, onProgress: onProgress);

  @override
  Future<void> mkdir(String path) => _sftp.mkdir(path);

  @override
  Future<void> rename(String from, String to) => _sftp.rename(from, to);

  @override
  Future<void> delete(RemoteEntry entry) async {
    if (entry.isDirectory && !entry.isLink) {
      for (final child in await list(entry.path)) {
        await delete(child);
      }
      await _sftp.rmdir(entry.path);
    } else {
      await _sftp.remove(entry.path);
    }
  }
}
