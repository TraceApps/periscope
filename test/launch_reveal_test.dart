import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/core/widgets/launch_reveal.dart';

void main() {
  final card = GlobalKey();

  /// A card in the corner and, over everything, the view the reveal opens.
  Widget app(int generation, {bool reduceMotion = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(800, 600),
        disableAnimations: reduceMotion,
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            left: 40,
            top: 60,
            width: 200,
            height: 120,
            child: SizedBox(key: card),
          ),
          Positioned.fill(
            child: LaunchReveal(
              generation: generation,
              child: const _Session(),
            ),
          ),
        ],
      ),
    ),
  );

  Rect? clipOf(WidgetTester t) {
    final clip = t.widget<ClipPath>(
      find.descendant(
        of: find.byType(LaunchReveal),
        matching: find.byType(ClipPath),
      ),
    );
    return clip.clipper?.getClip(const Size(800, 600)).getBounds();
  }

  testWidgets('a session opens out of the card it was launched from', (
    t,
  ) async {
    await t.pumpWidget(app(0));
    expect(clipOf(t), isNull);

    LaunchOrigin.from(card.currentContext!);
    await t.pumpWidget(app(1));
    await t.pump();
    final start = clipOf(t)!;
    expect(start.left, closeTo(40, 1));
    expect(start.top, closeTo(60, 1));
    expect(start.width, closeTo(200, 1));

    await t.pump(Tk.reveal ~/ 2);
    final middle = clipOf(t)!;
    expect(middle.width, greaterThan(200));
    expect(middle.width, lessThan(800));

    await t.pumpAndSettle();
    expect(clipOf(t), isNull, reason: 'the whole view once open');
  });

  testWidgets('without a card, or with reduced motion, it just appears', (
    t,
  ) async {
    await t.pumpWidget(app(0));
    await t.pumpWidget(app(1));
    await t.pump();
    expect(clipOf(t), isNull, reason: 'a widget or link has no card');

    await t.pumpWidget(app(1, reduceMotion: true));
    LaunchOrigin.from(card.currentContext!);
    await t.pumpWidget(app(2, reduceMotion: true));
    await t.pump();
    expect(clipOf(t), isNull);
  });

  testWidgets('an origin is used once', (t) async {
    await t.pumpWidget(app(0));
    LaunchOrigin.from(card.currentContext!);
    expect(LaunchOrigin.take(), isNotNull);
    expect(LaunchOrigin.take(), isNull);
  });

  // A session under the reveal is a live connection: rebuilt from scratch,
  // it disconnects and connects again, which krdp can take badly enough to
  // never send the new one a picture.
  testWidgets('what opens keeps its state, before, during and after', (
    t,
  ) async {
    _Session.starts = 0;
    await t.pumpWidget(app(0));
    LaunchOrigin.from(card.currentContext!);
    await t.pumpWidget(app(1));
    await t.pump(Tk.reveal ~/ 2);
    await t.pumpAndSettle();
    expect(_Session.starts, 1);
  });
}

/// Stands in for a session, counting how often it starts.
class _Session extends StatefulWidget {
  const _Session();

  static int starts = 0;

  @override
  State<_Session> createState() => _SessionState();
}

class _SessionState extends State<_Session> {
  @override
  void initState() {
    super.initState();
    _Session.starts++;
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.teal);
}
