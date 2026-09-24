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
