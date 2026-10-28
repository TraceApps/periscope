import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/files/downloads.dart';
import 'package:periscope/features/files/sftp_browser.dart';
import 'package:periscope/features/files/transfer_cancel.dart';

/// Path helpers run everywhere; the rest needs the sshd fixture
/// (test/fixtures/sshd) and PERISCOPE_SSHD=host:port.
void main() {
  test('formatBytes', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(1023), '1023 B');
    expect(formatBytes(1536), '1.5 KB');
    expect(formatBytes(250 * 1024 * 1024), '250 MB');
  });

  group('paths', () {
    // One name for a file on its way on every side (the agent's, the web
    // terminal's), left out of listings.
    test('an upload is written under the agent\'s part name', () {
      expect(
        SftpBrowser.partPath('/home/jo/report.pdf'),
        '/home/jo/.report.pdf.periscope-part',
      );
      expect(
        SftpBrowser.partPath(r'C:\Users\jo\a.txt'),
        r'C:\Users\jo\.a.txt.periscope-part',
      );
      // Each upload with a tag of its own, still a part file to every list.
      expect(
        SftpBrowser.partPath('/home/jo/report.pdf', tag: '0a1b2c3d'),
        '/home/jo/.report.pdf.0a1b2c3d.periscope-part',
      );
      expect(SftpBrowser.isPart('.report.pdf.0a1b2c3d.periscope-part'), isTrue);
      expect(SftpBrowser.partTag(), matches(RegExp(r'^[0-9a-f]{8}$')));
      expect(SftpBrowser.isPart('.report.pdf.periscope-part'), isTrue);
      expect(SftpBrowser.isPart('report.pdf.periscope-part'), isTrue);
      expect(SftpBrowser.isPart('report.pdf'), isFalse);
    });

    test('join', () {
      expect(SftpBrowser.join('/home/a', 'b'), '/home/a/b');
      expect(SftpBrowser.join('/', 'b'), '/b');
    });

    test('a Windows computer\'s paths go up to a drive and stop there', () {
      expect(
        SftpBrowser.join(r'C:\Users\jay', 'Documents'),
        r'C:\Users\jay\Documents',
      );
      expect(SftpBrowser.join(r'C:\', 'Users'), r'C:\Users');
      expect(SftpBrowser.parent(r'C:\Users\jay\Documents'), r'C:\Users\jay');
      expect(SftpBrowser.parent(r'C:\Users\jay/Documents'), r'C:\Users\jay');
      expect(SftpBrowser.parent(r'C:\Users'), r'C:\');
      expect(SftpBrowser.parent(r'C:\'), r'C:\');
      expect(SftpBrowser.isRoot(r'C:\'), isTrue);
      expect(SftpBrowser.isRoot('C:'), isTrue);
      expect(SftpBrowser.isRoot(r'C:\Users'), isFalse);
      // A share's top is a root too, so back can always leave.
      expect(SftpBrowser.parent(r'\\nas\media\films'), r'\\nas\media');
      expect(SftpBrowser.parent(r'\\nas\media'), r'\\nas\media');
      expect(SftpBrowser.isRoot(r'\\nas\media'), isTrue);
      expect(SftpBrowser.isRoot(r'\\nas'), isTrue);
      expect(SftpBrowser.isRoot(r'\\nas\media\films'), isFalse);
      // What Windows OpenSSH's SFTP gives, and forward slashes, keep their spelling.
      expect(SftpBrowser.join('/C:/Users/jay', 'x'), '/C:/Users/jay/x');
      expect(SftpBrowser.parent('/C:/Users/jay'), '/C:/Users');
      expect(SftpBrowser.parent('/C:/Users'), '/C:/');
      expect(SftpBrowser.parent('C:/Users/jay'), 'C:/Users');
      expect(SftpBrowser.parent('C:/Users'), 'C:/');
      expect(SftpBrowser.isRoot('/C:'), isTrue);
      expect(SftpBrowser.isRoot('/C:/'), isTrue);
      expect(SftpBrowser.isRoot('/C:/Users'), isFalse);
      // Odd spellings that can't be taken higher still let back leave.
      for (final odd in <String>['C:foo', r'\\', r'\\?\C:\x']) {
        expect(
          SftpBrowser.atTop(odd) || SftpBrowser.parent(odd) != odd,
          isTrue,
          reason: odd,
        );
      }
      expect(SftpBrowser.atTop('C:foo'), isTrue);
      expect(SftpBrowser.atTop(r'C:\Users'), isFalse);
      expect(SftpBrowser.atTop('/'), isTrue);
      // Unix paths are as they were, whatever is in a name.
      expect(SftpBrowser.isRoot('/'), isTrue);
      expect(SftpBrowser.isRoot('/home'), isFalse);
      expect(SftpBrowser.parent(r'/home/a\b'), '/home');
      expect(SftpBrowser.join('/home/a', 'b'), '/home/a/b');
    });

    test('going up from any path ends at a root, never forever', () {
      for (final start in <String>[
        r'C:\Users\jay\Documents\Deep',
        r'C:\Users/jay',
        '/a/b/c/d',
        r'\\nas\media\a\b',
        '/C:/Users/jay/Deep',
        'C:/a/b',
        'C:foo',
      ]) {
        var path = start;
        for (var i = 0; i < 20 && !SftpBrowser.atTop(path); i++) {
          path = SftpBrowser.parent(path);
        }
        expect(SftpBrowser.atTop(path), isTrue, reason: start);
      }
    });

    test('parent', () {
      expect(SftpBrowser.parent('/home/a/b'), '/home/a');
      expect(SftpBrowser.parent('/home/a/'), '/home');
      expect(SftpBrowser.parent('/home'), '/');
      expect(SftpBrowser.parent('/'), '/');
    });
  });

  final target = Platform.environment['PERISCOPE_SSHD'];
  final skip = target == null ? 'set PERISCOPE_SSHD=host:port to run' : false;

  test('upload, list, download, rename and delete against OpenSSH', () async {
    final parts = target!.split(':');
    final client = SSHClient(
      await SSHSocket.connect(parts.first, int.parse(parts.last)),
      username: 'periscope',
      onPasswordRequest: () => 'periscope',
      // The fixture is throwaway; key pinning is covered elsewhere.
      onVerifyHostKey: (_, _) => true,
    );
    addTearDown(client.close);
    final browser = SftpBrowser(await client.sftp());

    final home = await browser.home();
    expect(home, '/home/periscope');
    final dir = SftpBrowser.join(
      home,
      'periscope-test-${DateTime.now().microsecondsSinceEpoch}',
    );
    await browser.mkdir(dir);

    // Big enough to need several SFTP packets.
    final payload = Uint8List.fromList(
      List<int>.generate(300000, (i) => i * 7 % 251),
    );
    var reported = 0;
    await browser.upload(
      Stream<Uint8List>.value(payload),
      SftpBrowser.join(dir, 'b.bin'),
      onProgress: (n) => reported = n,
    );
    expect(reported, payload.length);
    await browser.mkdir(SftpBrowser.join(dir, 'Zeta'));
    await browser.upload(
      Stream<Uint8List>.value(Uint8List(3)),
      SftpBrowser.join(dir, 'a.txt'),
    );

    final listed = await browser.list(dir);
    expect(listed.map((e) => e.name), <String>['Zeta', 'a.txt', 'b.bin']);
    expect(listed.firstWhere((e) => e.name == 'b.bin').size, payload.length);

    final sink = StreamController<List<int>>();
    final received = <int>[];
    final done = sink.stream.listen(received.addAll).asFuture<void>();
    await browser.download(SftpBrowser.join(dir, 'b.bin'), sink.sink);
    await sink.close();
    await done;
    expect(received, payload);

    await browser.rename(
      SftpBrowser.join(dir, 'a.txt'),
      SftpBrowser.join(dir, 'c.txt'),
    );
    expect((await browser.list(dir)).map((e) => e.name), contains('c.txt'));

    await browser.delete(
      RemoteEntry(name: 'x', path: dir, isDirectory: true, isLink: false),
    );
    expect((await browser.list(home)).where((e) => e.path == dir), isEmpty);
  }, skip: skip);

  // An upload goes to a part file and takes the name only once all of it
  // is there: one that replaces a file replaces it whole, and one stopped
  // part way leaves the file as it was, with no part file behind.
  test('uploads replace whole, and Cancel leaves the old file', () async {
    final parts = target!.split(':');
    final client = SSHClient(
      await SSHSocket.connect(parts.first, int.parse(parts.last)),
      username: 'periscope',
      onPasswordRequest: () => 'periscope',
      onVerifyHostKey: (_, _) => true,
    );
    addTearDown(client.close);
    final browser = SftpBrowser(await client.sftp());
    final dir = SftpBrowser.join(
      await browser.home(),
      'periscope-cancel-${DateTime.now().microsecondsSinceEpoch}',
    );
    await browser.mkdir(dir);
    addTearDown(
      () => browser.delete(
        RemoteEntry(name: 'x', path: dir, isDirectory: true, isLink: false),
      ),
    );
    final path = SftpBrowser.join(dir, 'f.bin');
    Future<List<int>> read() async {
      final out = <int>[];
      final sink = StreamController<List<int>>();
      final done = sink.stream.listen(out.addAll).asFuture<void>();
      await browser.download(path, sink.sink);
      await sink.close();
      await done;
      return out;
    }

    await browser.upload(Stream<Uint8List>.value(Uint8List(10)), path);
    // Replaced: the server lets a finished part file take the name.
    final second = Uint8List.fromList(List<int>.filled(20, 7));
    await browser.upload(Stream<Uint8List>.value(second), path);
    expect(await read(), second);

    // Stopped after its first chunk: the old file stays, whole.
    final cancel = TransferCancel();
    Stream<Uint8List> chunks() async* {
      yield Uint8List(64 * 1024);
      cancel.cancel();
      yield Uint8List(64 * 1024);
      yield Uint8List(64 * 1024);
    }

    await expectLater(
      browser.upload(chunks(), path, cancel: cancel),
      throwsA(isA<TransferCancelled>()),
    );
    expect(await read(), second);
    expect(
      (await browser.list(dir)).map((e) => e.name),
      <String>['f.bin'],
      reason: 'no part file left behind',
    );

    // A download stopped part way ends with Canceled.
    await browser.upload(Stream<Uint8List>.value(Uint8List(2000000)), path);
    final stop = TransferCancel();
    final sink = StreamController<List<int>>();
    sink.stream.listen((_) {});
    var got = 0;
    await expectLater(
      browser.download(
        path,
        sink.sink,
        cancel: stop,
        onProgress: (n) {
          got = n;
          if (n > 100000) stop.cancel();
        },
      ),
      throwsA(isA<TransferCancelled>()),
    );
    expect(got, lessThan(2000000));
  }, skip: skip);
}
