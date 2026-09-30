import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../src/rust/api/agent.dart' as agent;
import 'sftp_browser.dart';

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
          )
          as Map<String, dynamic>;

  @override
  Future<String> home() async => (await _ask({'op': 'home'}))['path'] as String;

  /// Where files sent without a folder go: the computer's Downloads.
  Future<String> downloads() async =>
      (await _ask({'op': 'home'}))['downloads'] as String;

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final answer = await _ask({'op': 'list', 'path': path});
    final entries = <RemoteEntry>[
      for (final e in (answer['entries'] as List<dynamic>)
          .cast<Map<String, dynamic>>())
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
  }) async {
    final id = await agent.agentFilesStartWrite(
      textureId: textureId,
      path: remotePath,
      size: size,
    );
    var sent = 0;
    try {
      await for (final chunk in data) {
        await agent.agentFilesWriteChunk(
          textureId: textureId,
          id: id,
          data: chunk,
        );
        sent += chunk.length;
        onProgress?.call(sent);
      }
      await agent.agentFilesEndWrite(textureId: textureId, id: id);
    } catch (_) {
      try {
        agent.agentFilesCancel(textureId: textureId, id: id);
      } catch (_) {
        // The session's over: nothing to stop.
      }
      rethrow;
    }
  }

  @override
  Future<int> download(
    String remotePath,
    StreamSink<List<int>> sink, {
    void Function(int bytes)? onProgress,
  }) async {
    final read = await agent.agentFilesStartRead(
      textureId: textureId,
      path: remotePath,
    );
    var got = 0;
    while (true) {
      final chunk = await agent.agentFilesReadChunk(
        textureId: textureId,
        id: read.id,
      );
      if (chunk == null) return got;
      sink.add(chunk);
      got += chunk.length;
      onProgress?.call(got);
    }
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
