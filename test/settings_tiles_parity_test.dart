// A settings row's icon tile is the same on both sides: every row the web
// console leads with a tile (RowTile.svelte) has the icon the app's row for
// the same words has (settings_screen.dart, computer_screen.dart), and the
// tile is drawn as the app's (settings_widgets.dart _RowIcon).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _web = 'rust/crates/periscope-server/web/src';

String _kebab(String camel) => camel
    .replaceAllMapped(RegExp('[A-Z]'), (m) => '-${m[0]!.toLowerCase()}')
    .replaceAll('pictureInpicture', 'picture-in-picture');

void main() {
  // The app's: each icon and the words of the row it leads.
  final app = <String, String>{};
  for (final f in <String>[
    'lib/features/settings/settings_screen.dart',
    'lib/features/server/manage/computer_screen.dart',
  ]) {
    final s = File(f).readAsStringSync();
    for (final m in RegExp(
      r'icon:\s*(?:const\s+Icon\(\s*)?PsIcons\.(\w+)',
    ).allMatches(s)) {
      final tail = s.substring(m.end, (m.end + 500).clamp(0, s.length));
      final key = RegExp(
        r'(?:title|label):\s*(?:Text\()?(?:context\.)?l(?:10n)?\.(\w+)',
      ).firstMatch(tail)?[1];
      if (key != null) app.putIfAbsent(key, () => _kebab(m[1]!));
    }
  }

  test('every web row with a tile has the app\'s icon for it', () {
    final pairs = <(String, String, String)>[];
    for (final f in <String>[
      'lib/AppearanceCard.svelte',
      'lib/WakeSettingsCard.svelte',
      'lib/RemoteDesktopCard.svelte',
      'lib/TerminalCard.svelte',
      'pages/DeviceDetail.svelte',
    ]) {
      final s = File('$_web/$f').readAsStringSync();
      for (final m in RegExp(
        r'''<RowTile icon="([a-z-]+)" />\s*(?:<span class="what">)?\s*<(?:span|label)[^>]*>\{t\('(\w+)'\)''',
      ).allMatches(s)) {
        pairs.add((f, m[1]!, m[2]!));
      }
    }
    // Every settings row the two share (not the color pickers and the
    // like, which are their own groups on both sides).
    expect(pairs.length, greaterThanOrEqualTo(25));
    for (final (f, icon, key) in pairs) {
      expect(app[key], icon, reason: '$f: $key');
    }
  });

  test('the tile is the app\'s: 30 px, the small radius, a 17 px icon', () {
    final dart = File(
      'lib/core/widgets/settings_widgets.dart',
    ).readAsStringSync();
    expect(dart, contains('width: 30,\n      height: 30,'));
    expect(dart, contains('borderRadius: BorderRadius.circular(Tk.radiusSm),'));
    expect(dart, contains('Icon(icon, size: 17, color: color ?? c.textSecondary)'));
    final css = File('$_web/app.css').readAsStringSync();
    expect(
      css,
      contains(
        '.row-tile { display: inline-flex; align-items: center; justify-content: center; width: 30px; height: 30px; flex: none;\n'
        '  border-radius: var(--r-sm); background: var(--high); color: var(--text-2); }',
      ),
    );
    expect(
      File('$_web/lib/RowTile.svelte').readAsStringSync(),
      contains('<Icon name={icon} size={17} />'),
    );
  });
}
