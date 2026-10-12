import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host_os.dart';
import 'package:periscope/features/hosts/ui/os_badge.dart';

HostOs _os(String id, {String? kernel}) => HostOs(
  id: id,
  name: id,
  kernel: kernel,
  source: OsSource.ssh,
  checked: DateTime(2026),
);

void main() {
  testWidgets('known systems get their logo, Windows a window', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Row(
          children: <Widget>[
            OsBadge(os: _os('arch')),
            OsBadge(os: _os('windows')),
            OsBadge(os: _os('android')),
            OsBadge(os: _os('someday-linux', kernel: 'Linux 6.1')),
            OsBadge(os: _os('haiku', kernel: 'Haiku 1')),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(SvgPicture), findsNWidgets(2));
    expect(find.byIcon(PsIcons.appWindow), findsOneWidget);
    expect(find.byIcon(PsIcons.androidLogoFill), findsOneWidget);
    expect(find.byIcon(PsIcons.monitor), findsOneWidget);
  });

  test('every logo the badge names is bundled', () {
    final src = File('lib/features/hosts/ui/os_badge.dart').readAsStringSync();
    final names = RegExp(r"\('([a-z]+)', 0x").allMatches(src).map((m) => m[1]);
    for (final n in names) {
      expect(File('assets/os/$n.svg').existsSync(), isTrue, reason: n);
    }
  });
}
