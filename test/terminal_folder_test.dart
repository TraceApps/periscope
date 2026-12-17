import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/terminal/terminal_folder.dart';

void main() {
  test('reads the folder from an OSC 7 report', () {
    expect(
      folderFromOsc7(<String>['file://office/home/sam/My%20Files']),
      '/home/sam/My Files',
    );
    expect(folderFromOsc7(<String>['file:///tmp']), '/tmp');
    expect(folderFromOsc7(<String>['nonsense']), isNull);
  });

  test('the shell folder command is valid shell', () async {
    // Run locally: it must parse, and print nothing or an absolute path.
    final r = await Process.run('sh', <String>['-c', shellFolderCommand]);
    final out = (r.stdout as String).trim();
    expect(
      out.isEmpty || out.startsWith('/'),
      isTrue,
      reason: '$out ${r.stderr}',
    );
  }, skip: !Platform.isLinux);
}
