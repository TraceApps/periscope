import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/files/downloads.dart';
import 'package:periscope/features/files/sftp_browser.dart';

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
}
