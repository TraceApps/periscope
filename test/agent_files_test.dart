// Files fetched from a Periscope Agent's computer into a folder here
// (Choose Where to Save, files copied there): never over what's in the
// folder, and Cancel removes only what the transfer made. The agent is a
// fake behind the Rust bridge.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:periscope/features/files/agent_files.dart';
import 'package:periscope/features/files/transfer_cancel.dart';
import 'package:periscope/src/rust/api/agent.dart';
import 'package:periscope/src/rust/frb_generated.dart';

/// A computer's files: [files] by path, folders made of their paths (an
/// empty one as its path with a "/" at the end).
class _FakeAgent implements RustLibApi {
  final files = <String, List<int>>{};
  final reads = <int, List<Uint8List>>{};
  final cancelled = <int>[];
  var chunk = 4;
  var _next = 1;

  @override
  Future<String> crateApiAgentAgentFilesAsk({
    required int textureId,
    required String request,
  }) async {
    final r = jsonDecode(request) as Map<String, dynamic>;
    if (r['op'] != 'list') throw 'unexpected ${r['op']}';
    final dir = r['path'] as String;
    final names = <String, bool>{};
    for (final path in files.keys) {
      if (!path.startsWith('$dir/')) continue;
      final rest = path.substring(dir.length + 1).split('/');
      // A path ending in "/" is a folder with nothing in it.
      if (rest.first.isEmpty) continue;
      names[rest.first] = rest.length > 1;
    }
    return jsonEncode({
      'entries': [
        for (final e in names.entries)
          {'name': e.key, 'dir': e.value, 'size': 0},
      ],
    });
  }

  @override
  Future<AgentFileRead> crateApiAgentAgentFilesStartRead({
    required int textureId,
    required String path,
  }) async {
    final bytes = files[path]!;
    final id = _next++;
    reads[id] = [
      for (var i = 0; i < bytes.length; i += chunk)
        Uint8List.fromList(
          bytes.sublist(i, (i + chunk).clamp(0, bytes.length)),
        ),
    ];
    return AgentFileRead(id: id, size: bytes.length);
  }

  @override
  Future<Uint8List?> crateApiAgentAgentFilesReadChunk({
    required int textureId,
    required int id,
  }) async {
    final left = reads[id]!;
    return left.isEmpty ? null : left.removeAt(0);
  }

  @override
  void crateApiAgentAgentFilesCancel({
    required int textureId,
    required int id,
  }) => cancelled.add(id);

  @override
  bool crateApiAgentAgentFilesStoppedThere({required String error}) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A file here written slower than a download comes: what's added waits
/// until a flush lets it reach the disk.
class _SlowFile implements IOSink {
  var waiting = 0;
  var most = 0;
  var written = 0;

  @override
  void add(List<int> data) {
    waiting += data.length;
    if (waiting > most) most = waiting;
  }

  @override
  Future<void> flush() async {
    await Future<void>.delayed(const Duration(milliseconds: 1));
    written += waiting;
    waiting = 0;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final agent = _FakeAgent();
  setUpAll(() => RustLib.initMock(api: agent));
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('agent-files-');
    agent.files.clear();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String read(String name) => File(p.join(dir.path, name)).readAsStringSync();

  test(
    'a name already in the folder gets the next free one, never written over',
    () async {
      File(p.join(dir.path, 'report.pdf'))
          .writeAsStringSync("the person's own");
      File(p.join(dir.path, 'report (2).pdf'))
          .writeAsStringSync('an older copy');
      Directory(p.join(dir.path, 'Photos')).createSync();
      File(p.join(dir.path, 'Photos', 'a.jpg')).writeAsStringSync('mine');
      agent.files['/home/jo/report.pdf'] = utf8.encode('from the computer');
      agent.files['/home/jo/Photos/a.jpg'] = utf8.encode('theirs');
      agent.files['/srv/report.pdf'] = utf8.encode('another one');

      final here = await AgentFiles(1).fetchInto([
        '/home/jo/report.pdf',
        '/home/jo/Photos',
        '/srv/report.pdf',
      ], dir.path);

      expect(here.map(p.basename), [
        'report (3).pdf',
        'Photos (2)',
        'report (4).pdf',
      ]);
      expect(read('report.pdf'), "the person's own");
      expect(read('report (2).pdf'), 'an older copy');
      expect(read(p.join('Photos', 'a.jpg')), 'mine');
      expect(read('report (3).pdf'), 'from the computer');
      expect(read(p.join('Photos (2)', 'a.jpg')), 'theirs');
      expect(read('report (4).pdf'), 'another one');
    },
  );

  test(
    'names inside a folder that are one name here each get a free one, '
    'the whole folder saved',
    () async {
      // `a:b` is saved as `a_b` here; README and readme are one file on a
      // Windows or Mac disk (and so are taken as one everywhere, as the
      // browser viewer, which can't tell).
      agent.files['/home/jo/Docs/a:b'] = utf8.encode('colon');
      agent.files['/home/jo/Docs/a_b'] = utf8.encode('underscore');
      agent.files['/home/jo/Docs/README'] = utf8.encode('upper');
      agent.files['/home/jo/Docs/readme'] = utf8.encode('lower');
      agent.files['/home/jo/Docs/Sub/x.txt'] = utf8.encode('sub');
      agent.files['/home/jo/Docs/sub'] = utf8.encode('a file');

      await AgentFiles(1).fetchInto(['/home/jo/Docs'], dir.path);

      expect(read(p.join('Docs', 'a_b')), 'colon');
      expect(read(p.join('Docs', 'a_b (2)')), 'underscore');
      expect(read(p.join('Docs', 'README')), 'upper');
      expect(read(p.join('Docs', 'readme (2)')), 'lower');
      expect(read(p.join('Docs', 'Sub', 'x.txt')), 'sub');
      expect(read(p.join('Docs', 'sub (2)')), 'a file');
      expect(Directory(p.join(dir.path, 'Docs')).listSync(), hasLength(6));
    },
  );

  test('names in a folder are made safe, then each given a free one, as '
      'in the browser viewer (design/file-name-cases.json)', () {
    final cases =
        jsonDecode(File('design/file-name-cases.json').readAsStringSync())
            as Map<String, dynamic>;
    for (final c in cases['free'] as List) {
      final [names as List, saved as List] = c as List;
      final claimed = <String>{};
      expect(
        [for (final n in names) AgentFiles.savedName(dir.path, n as String, claimed)],
        saved,
        reason: jsonEncode(names),
      );
    }
  });

  test("Cancel part way removes only the transfer's own file", () async {
    File(p.join(dir.path, 'movie.mkv')).writeAsStringSync("the person's own");
    agent.files['/home/jo/movie.mkv'] = List<int>.filled(64, 65);
    final cancel = TransferCancel();

    await expectLater(
      AgentFiles(1).fetchInto(
        ['/home/jo/movie.mkv'],
        dir.path,
        cancel: cancel,
        onProgress: (done) {
          if (done >= 8) cancel.cancel();
        },
      ),
      throwsA(isA<TransferCancelled>()),
    );

    expect(read('movie.mkv'), "the person's own");
    expect(dir.listSync().map((e) => p.basename(e.path)), ['movie.mkv']);
    expect(agent.cancelled, isNotEmpty);
  });

  test(
    'Cancel before a file is in leaves none of the folders the save made, '
    'and one part way keeps only the folders of the files saved',
    () async {
      agent.files['/home/jo/Photos/2024/June/a.jpg'] = List<int>.filled(64, 1);
      agent.files['/home/jo/Photos/2024/July/b.jpg'] = List<int>.filled(64, 2);
      agent.files['/home/jo/Photos/Empty/'] = <int>[];
      final cancel = TransferCancel();
      await expectLater(
        AgentFiles(1).fetchInto(
          ['/home/jo/Photos'],
          dir.path,
          cancel: cancel,
          onProgress: (done) {
            if (done >= 8) cancel.cancel();
          },
        ),
        throwsA(isA<TransferCancelled>()),
      );
      expect(dir.listSync(), isEmpty);

      // The first file (July's, listed by name) whole, then Cancel on the
      // second.
      final second = TransferCancel();
      await expectLater(
        AgentFiles(1).fetchInto(
          ['/home/jo/Photos'],
          dir.path,
          cancel: second,
          onFile: (current, total) {
            if (current == 2) second.cancel();
          },
        ),
        throwsA(isA<TransferCancelled>()),
      );
      final left = dir
          .listSync(recursive: true)
          .map((e) => p.relative(e.path, from: dir.path))
          .toList()
        ..sort();
      expect(left, [
        'Photos',
        p.join('Photos', '2024'),
        p.join('Photos', '2024', 'July'),
        p.join('Photos', '2024', 'July', 'b.jpg'),
      ]);
    },
  );

  test('a folder with nothing in it is saved too', () async {
    agent.files['/home/jo/Photos/a.jpg'] = utf8.encode('photo');
    agent.files['/home/jo/Photos/Empty/'] = <int>[];
    agent.files['/home/jo/Nothing/'] = <int>[];
    final here = await AgentFiles(
      1,
    ).fetchInto(['/home/jo/Photos', '/home/jo/Nothing'], dir.path);
    expect(read(p.join('Photos', 'a.jpg')), 'photo');
    expect(Directory(p.join(dir.path, 'Photos', 'Empty')).existsSync(), isTrue);
    expect(Directory(p.join(dir.path, 'Nothing')).existsSync(), isTrue);
    expect(here.map(p.basename), ['Photos', 'Nothing']);
  });

  test('a download written slower than it comes waits for the disk, never piling up here', () async {
    // 20 MB in 60 KB parts, as the agent sends them.
    agent.files['/home/jo/big.iso'] = List<int>.filled(20 << 20, 7);
    final slow = _SlowFile();
    agent.chunk = 60 * 1024;
    try {
      final got = await AgentFiles(1).download('/home/jo/big.iso', slow);
      expect(got, 20 << 20);
      expect(slow.written + slow.waiting, 20 << 20);
      expect(
        slow.most,
        lessThanOrEqualTo(AgentFiles.unwrittenMost + 60 * 1024),
      );
    } finally {
      agent.chunk = 4;
    }
  });
}
