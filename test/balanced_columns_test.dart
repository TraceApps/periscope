import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/widgets/adaptive.dart';

Widget _box(String key, double height) =>
    SizedBox(key: ValueKey<String>(key), height: height);

Future<void> _lay(WidgetTester t, double width, List<Widget> children) {
  t.view.physicalSize = const Size(2000, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  return t.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: BalancedColumns(
            minColumnWidth: 400,
            spacing: 20,
            runSpacing: 10,
            children: children,
          ),
        ),
      ),
    ),
  );
}

Rect _at(WidgetTester t, String key) =>
    t.getRect(find.byKey(ValueKey<String>(key)));

void main() {
  test('columns by width: one on a phone, more as it widens', () {
    expect(BalancedColumns.columnsFor(390, minColumnWidth: 400), 1);
    expect(
      BalancedColumns.columnsFor(820, minColumnWidth: 400, spacing: 20),
      2,
    );
    expect(
      BalancedColumns.columnsFor(1260, minColumnWidth: 400, spacing: 20),
      3,
    );
    expect(
      BalancedColumns.columnsFor(9000, minColumnWidth: 400, maxColumns: 4),
      4,
    );
  });

  testWidgets('one column stacks in order', (t) async {
    await _lay(t, 390, <Widget>[_box('a', 100), _box('b', 50)]);
    expect(_at(t, 'a'), const Rect.fromLTWH(0, 0, 390, 100));
    expect(_at(t, 'b'), const Rect.fromLTWH(0, 110, 390, 50));
  });

  testWidgets('each block goes in the shortest column', (t) async {
    // Two columns of 400.
    await _lay(t, 820, <Widget>[
      _box('a', 300),
      _box('b', 100),
      _box('c', 100),
      _box('d', 100),
    ]);
    expect(_at(t, 'a').topLeft, Offset.zero);
    expect(_at(t, 'b').topLeft, const Offset(420, 0));
    // b's column is shorter, so c goes under b, and d under c.
    expect(_at(t, 'c').topLeft, const Offset(420, 110));
    expect(_at(t, 'd').topLeft, const Offset(420, 220));
    expect(_at(t, 'a').width, 400);
    // As tall as the taller column.
    expect(t.getSize(find.byType(BalancedColumns)).height, 320);
  });

  testWidgets('a full-width block spans every column, below the rest', (
    t,
  ) async {
    await _lay(t, 820, <Widget>[
      _box('a', 300),
      _box('b', 100),
      const FullWidth(
        child: SizedBox(key: ValueKey<String>('wide'), height: 40),
      ),
      _box('c', 50),
    ]);
    expect(_at(t, 'wide'), const Rect.fromLTWH(0, 310, 820, 40));
    expect(_at(t, 'c').topLeft, const Offset(0, 360));
  });

  testWidgets('taps reach the block under them', (t) async {
    var tapped = '';
    await _lay(t, 820, <Widget>[
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => tapped = 'a',
        child: _box('a', 100),
      ),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => tapped = 'b',
        child: _box('b', 100),
      ),
    ]);
    await t.tapAt(const Offset(500, 50));
    expect(tapped, 'b');
  });
}
