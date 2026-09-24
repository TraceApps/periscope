import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/widgets/motion.dart';

void main() {
  Widget stack(int index) => MaterialApp(
    home: FadeIndexedStack(
      index: index,
      children: const <Widget>[
        Text('hosts'),
        Text('sessions'),
        Text('settings'),
      ],
    ),
  );

  double opacityOf(WidgetTester tester, String label) => tester
      .widget<AnimatedOpacity>(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  // Going back down the stack left the upper screen fully opaque on top,
  // because hiding it also muted the animation meant to fade it out.
  testWidgets('switching back from a later tab fades that tab out', (
    tester,
  ) async {
    await tester.pumpWidget(stack(2));
    await tester.pumpAndSettle();
    await tester.pumpWidget(stack(0));
    await tester.pumpAndSettle();

    expect(opacityOf(tester, 'hosts'), 1);
    expect(opacityOf(tester, 'settings'), 0);
    final settingsFade = tester.renderObject<RenderAnimatedOpacity>(
      find.ancestor(
        of: find.text('settings'),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(settingsFade.opacity.value, 0);
  });
}
