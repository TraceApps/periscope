import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import 'transfer_cancel.dart';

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

  /// Writes [data] to [remotePath], replacing any file already there only
  /// once it has all arrived (a stopped or failed one leaves the old file);
  /// [size] is its length, when known. [cancel] stops it, with
  /// [TransferCancelled].
  Future<void> upload(
    Stream<Uint8List> data,
    String remotePath, {
    int? size,
    void Function(int bytes)? onProgress,
    TransferCancel? cancel,
  });

  /// Streams [remotePath] into [sink]; the bytes it had. [cancel] stops it,
  /// with [TransferCancelled].
  Future<int> download(
    String remotePath,
    StreamSink<List<int>> sink, {
    void Function(int bytes)? onProgress,
    TransferCancel? cancel,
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

  /// Where an upload to [path] is written until it's whole, the agent's and
  /// the web console's name for it (periscope-stream's host_files
  /// part_name): beside it, hidden where a leading dot hides it.
  /// [tag]: the upload's own (8 hex digits), so two uploads to one place
  /// at once (the web terminal's, another of yours) never share one.
  static String partPath(String path, {String? tag}) {
    final i = path.lastIndexOf(_separator);
    final own = tag == null ? '' : '.$tag';
    return '${path.substring(0, i + 1)}.${path.substring(i + 1)}$own.periscope-part';
  }

  /// A part file's own tag.
  static String partTag() =>
      Random.secure().nextInt(1 << 32).toRadixString(16).padLeft(8, '0');

  /// Whether [name] is a file still on its way ([partPath]), left out of
  /// every listing.
  static bool isPart(String name) => name.endsWith('.periscope-part');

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
        if (n.filename != '.' && n.filename != '..' && !isPart(n.filename))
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
    TransferCancel? cancel,
  }) async {
    // Written beside it, and put in its place once all of it is there: a
    // stopped or broken upload leaves the file that was there (or none),
    // never a truncated one, as the agent does with its .part files.
    final part = partPath(remotePath, tag: partTag());
    final file = await _sftp.open(
      part,
      mode:
          SftpFileOpenMode.create |
          SftpFileOpenMode.truncate |
          SftpFileOpenMode.write,
    );
    try {
      try {
        await file
            .write(
              data.map((chunk) {
                cancel?.check();
                return chunk;
              }),
              onProgress: onProgress,
            )
            .done;
      } finally {
        await file.close();
      }
      cancel?.check();
      try {
        await _sftp.rename(part, remotePath);
      } on SftpStatusError {
        // A server without POSIX rename won't replace a file: the old one
        // goes first.
        await _sftp.remove(remotePath);
        await _sftp.rename(part, remotePath);
      }
    } catch (_) {
      try {
        await _sftp.remove(part);
      } catch (_) {
        // The connection's gone: nothing more to tidy.
      }
      rethrow;
    }
  }

  @override
  Future<int> download(
    String remotePath,
    StreamSink<List<int>> sink, {
    void Function(int bytes)? onProgress,
    TransferCancel? cancel,
  }) => _sftp.download(
    remotePath,
    cancel == null ? sink : _CancellableSink(sink, cancel),
    onProgress: onProgress,
  );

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

/// A sink that ends a download with [TransferCancelled] once [cancel] is
/// cancelled, at the next bytes to arrive.
class _CancellableSink implements StreamSink<List<int>> {
  _CancellableSink(this._sink, this._cancel);
  final StreamSink<List<int>> _sink;
  final TransferCancel _cancel;

  @override
  void add(List<int> data) {
    _cancel.check();
    _sink.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _sink.addError(error, stackTrace);

  // Read here rather than handed on: an error inside the sink's own
  // addStream goes down its stream instead of ending the download, and
  // leaving the loop stops the reads from the server.
  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final d in stream) {
      _cancel.check();
      _sink.add(d);
    }
  }

  @override
  Future<void> close() => _sink.close();

  @override
  Future<void> get done => _sink.done;
}
