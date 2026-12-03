import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../core/file_names.dart';
import '../../src/rust/api/agent.dart' as agent;
import 'sftp_browser.dart';
import 'transfer_cancel.dart';

/// A computer's files over its Periscope Agent session: no SSH needed, the
/// session that shows the screen carries them too, on a channel of their
/// own (the agent's files.rs).
class AgentFiles implements RemoteFiles {
  AgentFiles(this.textureId);

  /// The session's.
  final int textureId;

  Future<Map<String, dynamic>> _ask(Map<String, Object?> request) async =>
      jsonDecode(
        await agent.agentFilesAsk(
          textureId: textureId,
          request: jsonEncode(request),
        ),
      ) as Map<String, dynamic>;

  @override
  Future<String> home() async => (await _ask({'op': 'home'}))['path'] as String;

  /// Where files sent without a folder go: the computer's Downloads.
  Future<String> downloads() async =>
      (await _ask({'op': 'home'}))['downloads'] as String;

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final answer = await _ask({'op': 'list', 'path': path});
    final entries = <RemoteEntry>[
      for (final e
          in (answer['entries'] as List<dynamic>).cast<Map<String, dynamic>>())
        RemoteEntry(
          name: e['name'] as String,
          path: SftpBrowser.join(path, e['name'] as String),
          isDirectory: e['dir'] == true,
          isLink: e['link'] == true,
          size: (e['size'] as num?)?.toInt(),
          modified: e['modified'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(
                  (e['modified'] as num).toInt() * 1000,
                ),
        ),
    ];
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
    cancel?.check();
    final id = await agent.agentFilesStartWrite(
      textureId: textureId,
      path: remotePath,
      size: size,
    );
    // Stopped while a chunk waits for room (a slow link, or one being made
    // again): the wait ends at once, not at the next chunk.
    cancel?.onCancel(() {
      try {
        agent.agentFilesCancel(textureId: textureId, id: id);
      } catch (_) {
        // The session's over: nothing to stop.
      }
    });
    var sent = 0;
    try {
      await for (final chunk in data) {
        // Stopped: the agent is told (below), and drops the half-written
        // file.
        cancel?.check();
        await agent.agentFilesWriteChunk(
          textureId: textureId,
          id: id,
          data: chunk,
        );
        sent += chunk.length;
        onProgress?.call(sent);
      }
      await agent.agentFilesEndWrite(textureId: textureId, id: id);
    } catch (e) {
      try {
        agent.agentFilesCancel(textureId: textureId, id: id);
      } catch (_) {
        // The session's over: nothing to stop.
      }
      cancel?.check();
      _stoppedThere(e);
      rethrow;
    }
  }

  /// The most of a download that waits in memory to be written here.
  static const unwrittenMost = 4 << 20;

  @override
  Future<int> download(
    String remotePath,
    StreamSink<List<int>> sink, {
    void Function(int bytes)? onProgress,
    TransferCancel? cancel,
  }) async {
    cancel?.check();
    final read = await agent.agentFilesStartRead(
      textureId: textureId,
      path: remotePath,
    );
    // Stopped: the agent stops reading and sending at once, which also ends
    // the wait for the next chunk.
    cancel?.onCancel(() {
      try {
        agent.agentFilesCancel(textureId: textureId, id: read.id);
      } catch (_) {
        // The session's over: nothing to stop.
      }
    });
    var got = 0;
    // A file here that's written slower than it comes: what waits to be
    // written is let reach the disk before the next part is taken, so it
    // waits in the session instead, which holds the computer back (the
    // browser viewer's pause and resume).
    var unwritten = 0;
    try {
      while (true) {
        final chunk = await agent.agentFilesReadChunk(
          textureId: textureId,
          id: read.id,
        );
        cancel?.check();
        if (chunk == null) return got;
        sink.add(chunk);
        got += chunk.length;
        onProgress?.call(got);
        unwritten += chunk.length;
        if (sink is IOSink && unwritten >= unwrittenMost) {
          await sink.flush();
          unwritten = 0;
        }
      }
    } catch (e) {
      // A read that ends with an error: the agent told to stop it too.
      cancel?.check();
      try {
        agent.agentFilesCancel(textureId: textureId, id: read.id);
      } catch (_) {}
      _stoppedThere(e);
      rethrow;
    }
  }

  /// [e], the other end's person stopping the transfer (a phone being
  /// helped), thrown as [TransferStoppedThere] rather than a failure.
  void _stoppedThere(Object e) {
    if (e is String && agent.agentFilesStoppedThere(error: e)) {
      throw TransferStoppedThere(e);
    }
  }

  /// A folder of its own on the computer, for files sent there to paste.
  Future<String> temp() async => (await _ask({'op': 'temp'}))['path'] as String;

  /// Puts [paths] (on the computer) on its clipboard, as a file manager's
  /// copy: ready to paste there.
  Future<void> paste(List<String> paths) =>
      _ask({'op': 'paste', 'paths': paths});

  /// [local] files and folders (here) sent to a folder of their own on the
  /// computer, folders whole, for [paste]: where they are there.
  /// [onProgress] hears the bytes sent of all of them.
  Future<List<String>> sendForPaste(
    List<String> local, {
    void Function(int done, int total)? onProgress,
    TransferCancel? cancel,
  }) async {
    final files = <(File, String)>[];
    final dirs = <String>[];
    for (final path in local) {
      final name = p.basename(path);
      switch (FileSystemEntity.typeSync(path, followLinks: false)) {
        case FileSystemEntityType.directory:
          dirs.add(name);
          await for (final e in Directory(
            path,
          ).list(recursive: true, followLinks: false)) {
            final rel = p.posix.joinAll(<String>[
              name,
              ...p.split(p.relative(e.path, from: path)),
            ]);
            if (e is File) {
              files.add((e, rel));
            } else if (e is Directory) {
              dirs.add(rel);
            }
          }
        case FileSystemEntityType.file:
          files.add((File(path), name));
        default:
          break;
      }
    }
    final total = files.fold<int>(0, (n, f) => n + f.$1.lengthSync());
    final there = await temp();
    for (final d in dirs) {
      try {
        await mkdir(SftpBrowser.join(there, d));
      } catch (_) {
        // Made already, as a file's folder.
      }
    }
    var done = 0;
    for (final (file, rel) in files) {
      cancel?.check();
      final before = done;
      await upload(
        file.openRead().map((c) => c is Uint8List ? c : Uint8List.fromList(c)),
        SftpBrowser.join(there, rel),
        size: file.lengthSync(),
        onProgress: (n) => onProgress?.call(before + n, total),
        cancel: cancel,
      );
      done = before + file.lengthSync();
    }
    return <String>[
      for (final path in local) SftpBrowser.join(there, p.basename(path)),
    ];
  }

  /// Files and folders on the computer ([paths] there) fetched into [dir]
  /// here, folders whole: what's here now. A name already in [dir] (or
  /// taken by an earlier one of [paths]) gets the next free one, "name (2)"
  /// as every other download, so nothing there is written over; so does a
  /// name inside a folder that lands on another one there once made safe
  /// here (`a:b` and `a_b`) or by capitals alone (`README`, `readme`), as
  /// the browser viewer's save into a folder. Folders are made as their
  /// files need them (an empty one at the end), and a save that stops or
  /// fails removes the ones it made that it left empty. Everything in them
  /// is found first, so [onFile] can say which file of how many is coming
  /// (as the browser viewer's "Saving 2 of 5"), and [onProgress] hears the
  /// bytes of all of them.
  Future<List<String>> fetchInto(
    List<String> paths,
    String dir, {
    void Function(int done)? onProgress,
    void Function(int current, int total)? onFile,
    TransferCancel? cancel,
  }) async {
    final folders = <String>[];
    final files = <(String, String)>[];
    Future<void> find(String there, String here) async {
      cancel?.check();
      final entries = await list(p.posix.dirname(there));
      final entry = entries.where((e) => e.path == there).firstOrNull;
      if (entry != null && entry.isDirectory) {
        folders.add(here);
        // Names free in this folder, as at the top.
        final claimed = <String>{};
        for (final child in await list(there)) {
          await find(
            child.path,
            p.join(here, savedName(here, child.name, claimed)),
          );
        }
        return;
      }
      files.add((there, here));
    }

    final out = <String>[];
    final claimed = <String>{};
    for (final there in paths) {
      final here = p.join(
        dir,
        savedName(dir, p.posix.basename(there), claimed),
      );
      await find(there, here);
      out.add(here);
    }
    // Folders this save made, in the order made.
    final made = <String>[];
    Future<void> folder(String path) async {
      if (p.equals(path, dir) || Directory(path).existsSync()) return;
      await folder(p.dirname(path));
      await Directory(path).create();
      made.add(path);
    }

    try {
      var done = 0;
      for (final (i, (there, here)) in files.indexed) {
        cancel?.check();
        onFile?.call(i + 1, files.length);
        await folder(p.dirname(here));
        // Made new here (its name was free): never a file that was there,
        // so the one removed below is always this transfer's own.
        final file = await File(here).create(exclusive: true);
        final sink = file.openWrite();
        try {
          final before = done;
          await download(
            there,
            sink,
            onProgress: (n) {
              done = before + n;
              onProgress?.call(done);
            },
            cancel: cancel,
          );
        } catch (_) {
          // Stopped or failed part way: the half-written file goes, so a
          // folder chosen here isn't left with a broken copy.
          await sink.close();
          if (file.existsSync()) await file.delete();
          rethrow;
        }
        await sink.close();
      }
      // Folders with nothing in them, made too.
      for (final f in folders) {
        await folder(f);
      }
    } catch (_) {
      // Only the folders this save made, and only those left empty (a file
      // saved before it stopped keeps its folder), the deepest first.
      for (final f in made.reversed) {
        try {
          if (Directory(f).listSync().isEmpty) Directory(f).deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
    return out;
  }

  /// What a file or folder the computer calls [name] is saved as in [dir]:
  /// made one file here ([safeFileName]), then the next free name after
  /// those in [claimed] (which it joins), as the browser viewer's
  /// freeNames and innerNames (design/file-name-cases.json).
  static String savedName(String dir, String name, Set<String> claimed) =>
      _freeName(dir, safeFileName(name), claimed);

  /// [name], or "name (2)" and so on, free in [dir] and not in [claimed]
  /// (which it joins).
  static String _freeName(String dir, String name, Set<String> claimed) {
    final ext = p.extension(name);
    final stem = ext.isEmpty
        ? name
        : name.substring(0, name.length - ext.length);
    var candidate = name;
    for (
      var n = 2;
      claimed.contains(candidate.toLowerCase()) ||
          FileSystemEntity.typeSync(
                p.join(dir, candidate),
                followLinks: false,
              ) !=
              FileSystemEntityType.notFound;
      n++
    ) {
      candidate = '$stem ($n)$ext';
    }
    claimed.add(candidate.toLowerCase());
    return candidate;
  }

  @override
  Future<void> mkdir(String path) => _ask({'op': 'mkdir', 'path': path});

  @override
  Future<void> rename(String from, String to) =>
      _ask({'op': 'rename', 'from': from, 'to': to});

  @override
  Future<void> delete(RemoteEntry entry) =>
      _ask({'op': 'delete', 'path': entry.path});
}
