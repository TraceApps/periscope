import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One picture per meaning (design/icon-meanings.json): every icon the app,
/// the web console and the browser viewer draw is some meaning's picture,
/// and no picture belongs to two meanings.
void main() {
  final table =
      jsonDecode(File('design/icon-meanings.json').readAsStringSync()) as Map;
  final meanings = (table['meanings'] as List).cast<Map>();
  String kebab(String camel) =>
      const <String, String>{
        'pictureInpicture': 'picture-in-picture',
        'arrowUUpLeft': 'arrow-u-up-left',
      }[camel] ??
      camel
          .replaceAllMapped(
            RegExp(r'(?<=[a-z0-9])([A-Z0-9])'),
            (m) => '-${m[1]!.toLowerCase()}',
          )
          .toLowerCase();

  final owner = <String, String>{};
  test('no picture belongs to two meanings', () {
    for (final m in meanings) {
      for (final g in <String>[
        m['glyph'] as String,
        ...((m['states'] as List?) ?? const <Object?>[]).cast<String>(),
      ]) {
        expect(
          owner.putIfAbsent(g, () => m['meaning'] as String),
          m['meaning'],
          reason: '$g is both ${owner[g]} and ${m['meaning']}',
        );
      }
    }
  });

  Set<String> pictures() => <String>{
    for (final m in meanings) ...<String>[
      m['glyph'] as String,
      ...((m['states'] as List?) ?? const <Object?>[]).cast<String>(),
    ],
  };

  test('every icon the app draws is a meaning\'s picture', () {
    final dart = File('lib/core/theme/ps_icons.g.dart').readAsStringSync();
    final used = RegExp(r'static const IconData (\w+) =')
        .allMatches(dart)
        .map((m) => m[1]!)
        .map((n) => n.endsWith('Fill') ? n.substring(0, n.length - 4) : n)
        .map(kebab)
        .toSet();
    expect(used.difference(pictures()), isEmpty);
  });

  test('every icon the web console and the viewer draw is one too', () {
    final web =
        jsonDecode(File('design/web-icons.json').readAsStringSync()) as Map;
    final names = web.keys
        .where((k) => !(k as String).startsWith('_'))
        .map((k) => (k as String).replaceFirst(RegExp(r'-fill$'), ''))
        .toSet();
    expect(names.difference(pictures()), isEmpty);
    final viewer = File('tool/icons.py').readAsStringSync();
    final list = RegExp(
      r'VIEWER_NAMES = \[(.*?)\]',
      dotAll: true,
    ).firstMatch(viewer)![1]!;
    final viewerNames = RegExp(r'"([a-z0-9-]+)"')
        .allMatches(list)
        .map((m) => m[1]!.replaceFirst(RegExp(r'-fill$'), ''))
        .toSet();
    expect(viewerNames.difference(pictures()), isEmpty);
  });

  test('a meaning with two pictures uses both in the app', () {
    // A toggle drawn the same either way (Stop Recording as Record) has
    // lost its second picture.
    final dart = File('lib/core/theme/ps_icons.g.dart').readAsStringSync();
    final used = RegExp(r'static const IconData (\w+) =')
        .allMatches(dart)
        .map((m) => m[1]!)
        .map((n) => n.endsWith('Fill') ? n.substring(0, n.length - 4) : n)
        .map(kebab)
        .toSet();
    for (final m in meanings) {
      for (final g
          in ((m['states'] as List?) ?? const <Object?>[]).cast<String>()) {
        expect(used, contains(g), reason: '${m['meaning']}: $g');
      }
    }
  });
}
