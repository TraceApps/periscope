import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/platform/mouse_capture.dart';

class _Counter extends StatefulWidget {
  const _Counter();
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int taps = 0;
  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(
      onPressed: () => setState(() => taps++),
      child: Text('taps $taps'),
    ),
  );
}

void main() {
  tearDown(() => mouseCaptured.value = false);

  testWidgets(
    'captured, the window takes no clicks and shows no cursor of its own',
    (tester) async {
      final cursors = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.mouseCursor,
        (call) async {
          if (call.method == 'activateSystemCursor') {
            cursors.add((call.arguments as Map)['kind'] as String);
          }
          return null;
        },
      );
      await tester.pumpWidget(
        const MouseCaptureShield(
          child: MaterialApp(home: Scaffold(body: _Counter())),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(find.byType(TextButton)));
      await tester.pump();
      await tester.tap(find.byType(TextButton));
      await tester.pump();
      expect(find.text('taps 1'), findsOneWidget);

      mouseCaptured.value = true;
      await tester.pump();
      // A click on what was a button, the title bar's Close say: nothing.
      await tester.tapAt(tester.getCenter(find.byType(TextButton)));
      await tester.pump();
      expect(find.text('taps 1'), findsOneWidget);
      await mouse.moveBy(const Offset(1, 0));
      await tester.pump();
      expect(cursors.last, 'none');

      // Let go: the same widgets, their state kept, clickable again.
      mouseCaptured.value = false;
      await tester.pump();
      await tester.tap(find.byType(TextButton));
      await tester.pump();
      expect(find.text('taps 2'), findsOneWidget);
      await mouse.moveBy(const Offset(1, 0));
      await tester.pump();
      expect(cursors.last, isNot('none'));
      await mouse.removePointer();
    },
  );
}
