// The settled rule: details on one line are joined with commas ("3.0 MB,
// 5 min ago", "11 computers, 5 online, 2 asleep"), never middle dots, on the
// app, the web console, the viewer and the agent's own pages alike.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A key on a keyboard, not a separator (the Spanish layout's Shift+3).
const List<String> keyboards = <String>[
  'lib/features/session/keyboard_layouts.dart',
  'rust/crates/periscope-server/web/src/lib/keyboard-layouts.js',
];

void main() {
  test('no middle dot joins words anywhere people read them', () {
    final roots = <String>[
      'lib',
      'rust/crates/periscope-server/web/src',
      'rust/crates/periscope-agent/src',
    ];
    final found = <String>[];
    for (final root in roots) {
      for (final f in Directory(root).listSync(recursive: true)) {
        if (f is! File) continue;
        final p = f.path;
        if (p.contains('/l10n/generated/') || keyboards.contains(p)) continue;
        if (!RegExp(r'\.(dart|js|svelte|html|rs|arb)$').hasMatch(p)) continue;
        final lines = f.readAsLinesSync();
        for (final (i, line) in lines.indexed) {
          if (line.contains('·')) found.add('$p:${i + 1}');
        }
      }
    }
    expect(found, isEmpty);
  });

  test("the viewer's file rows and guest line read as the web's and the app's", () {
    final viewer = File(
      'rust/crates/periscope-agent/src/viewer.html',
    ).readAsStringSync();
    final web = File(
      'rust/crates/periscope-server/web/src/lib/file-rows.js',
    ).readAsStringSync();
    const meta =
        "[e.dir || e.size == null ? '' : bytes(e.size), e.modified ? ago(e.modified) : ''].filter(Boolean).join(', ')";
    expect(viewer, contains(meta));
    expect(web, contains(meta));
    expect(
      viewer,
      contains(
        "[GUEST.by && `Shared by \${GUEST.by}`, GUEST.expires && guestLeft()].filter(Boolean).join(', ')",
      ),
    );
  });
}
