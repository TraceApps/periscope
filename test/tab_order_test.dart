import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/sessions/tab_order.dart';

/// Moving session tabs and grouping them: the same cases as the web
/// terminal's (web/tests/tab-order.test.mjs), from one file.
void main() {
  final all =
      jsonDecode(File('test/fixtures/tab_order.json').readAsStringSync())
          as Map<String, Object?>;

  List<TabPlace> read(String s) => <TabPlace>[
    for (final t in s.split(' '))
      (
        id: t.split(':').first,
        group: t.contains(':') ? int.parse(t.split(':').last) : null,
      ),
  ];
  String write(List<TabPlace> tabs) => <String>[
    for (final t in tabs) t.group == null ? t.id : '${t.id}:${t.group}',
  ].join(' ');

  for (final c in (all['cases']! as List).cast<Map<String, Object?>>()) {
    final tabs = read(c['tabs']! as String);
    final a = c['args']! as List;
    test('${c['op']}: ${c['why']}', () {
      final got = switch (c['op']) {
        'moveTab' => moveTab(
          tabs,
          a[0] as String,
          a[1] as int,
          into: a.length > 2 ? (a[2] as Map)['into'] as int? : null,
          out: a.length > 2 && (a[2] as Map)['out'] == true,
        ),
        'moveGroup' => moveGroup(tabs, a[0] as int, a[1] as int),
        'stepTab' => stepTab(tabs, a[0] as String, a[1] as int),
        'stepGroup' => stepGroup(tabs, a[0] as int, a[1] as int),
        'addToGroup' => addToGroup(tabs, a[0] as String, a[1] as int),
        'removeFromGroup' => removeFromGroup(tabs, a[0] as String),
        'ungroup' => ungroup(tabs, a[0] as int),
        final op => throw StateError('$op'),
      };
      expect(write(got), c['want']);
    });
  }

  final strip = <StripItem>[
    for (final i in (all['strip']! as List).cast<Map<String, Object?>>())
      (
        start: (i['start']! as num).toDouble(),
        end: (i['end']! as num).toDouble(),
        index: i['index']! as int,
        group: i['group'] as int?,
        name: i['name']! as bool,
        collapsed: i['collapsed']! as bool,
        first: i['first']! as bool,
      ),
  ];
  for (final d in (all['drops']! as List).cast<Map<String, Object?>>()) {
    test('drop ${d['why']}', () {
      final w = d['want']! as Map;
      expect(
        dropSpot(strip, all['count']! as int, (d['x']! as num).toDouble()),
        (
          index: w['index'] as int,
          into: w['into'] as int?,
          out: w['out'] as bool,
          mark: w['mark'] as int,
          on: w['on'] as bool,
        ),
      );
    });
  }

  test('a group gets the first color no other has', () {
    expect(nextGroupColor(const <String>[]), 'Blue');
    expect(nextGroupColor(const <String>['Blue', 'Purple']), 'Mint');
    expect(nextGroupColor(tabGroupColors), 'Blue');
  });
}
