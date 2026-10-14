import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/platform/desktop_integration.dart';

void main() {
  // A new icon the same size as the one installed still replaces it (it
  // was compared by size, so a redrawn icon could stay the old one).
  test('a changed icon of the same size is installed', () async {
    final root = Directory.systemTemp.createTempSync('periscope-integrate');
    addTearDown(() => root.deleteSync(recursive: true));
    const name = 'icons/hicolor/256x256/apps/app.periscope.remote.png';
    final shipped = File('${root.path}/appdir/usr/share/$name')
      ..createSync(recursive: true)
      ..writeAsBytesSync(<int>[1, 2, 3, 4]);
    final installed = File('${root.path}/data/$name')
      ..createSync(recursive: true)
      ..writeAsBytesSync(<int>[9, 9, 9, 9]);
    await integrateAppImage(
      environment: <String, String>{
        'APPIMAGE': '${root.path}/Periscope.AppImage',
        'APPDIR': '${root.path}/appdir',
        'HOME': root.path,
        'XDG_DATA_HOME': '${root.path}/data',
      },
    );
    expect(installed.readAsBytesSync(), shipped.readAsBytesSync());
    expect(
      File(
        '${root.path}/data/applications/app.periscope.remote.desktop',
      ).readAsStringSync(),
      contains('Icon=app.periscope.remote'),
    );
  }, testOn: 'linux');
}
