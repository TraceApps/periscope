import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/session/together_logic.dart';
import 'package:periscope/features/session/together_words.dart';
import 'package:periscope/features/session/widgets/agent_auth_dialog.dart';
import 'package:periscope/features/session/widgets/session_overlay.dart';
import 'package:periscope/features/session/widgets/together_view.dart';
import 'package:periscope/l10n/l10n.dart';

import 'harness.dart';

/// Together's surfaces (next4-design.html, section 4) at a phone's 390 and
/// a desktop's 1440, over a made-up desktop: In Use, the bar's faces and
/// Watching, the people sheet, the ask card and the named pointers.

const Size _phone = Size(390, 844);
const Size _desk = Size(1440, 900);

const String _host = 'DESK-OFFICE';

TogetherPeople _room({
  required int you,
  int? control = 1,
  bool manage = false,
  bool help = false,
  List<int> asks = const <int>[],
}) => TogetherPeople(
  you: you,
  control: control,
  manage: manage,
  help: help,
  asks: asks,
  people: const <TogetherPerson>[
    TogetherPerson(
      id: 1,
      name: 'Sam Rivera',
      device: 'Chrome on Windows',
      color: '#ff9f5f',
      control: true,
      active: true,
    ),
    TogetherPerson(
      id: 2,
      name: 'Jodie',
      device: 'Periscope on Linux',
      color: '#5fb4ff',
      control: true,
    ),
    TogetherPerson(
      id: 3,
      name: 'Guest (link Desk)',
      device: 'Firefox on macOS',
      color: '#c58bff',
      guest: true,
    ),
  ],
);

Future<void> _render(
  WidgetTester tester,
  String name,
  Size size,
  Widget Function(BuildContext context, bool narrow) body,
) async {
  tester.view.physicalSize = size * (size.width < 520 ? 2 : 1);
  tester.view.devicePixelRatio = size.width < 520 ? 2 : 1;
  addTearDown(tester.view.reset);
  final png = (await tester.runAsync(
    () => PreviewStore.encodePng(1280, 720, fakeDesktop(1280, 720, 215)),
  ))!;
  final desktop = MemoryImage(png);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildTheme(Brightness.dark),
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Builder(
          builder: (context) => Stack(
            children: <Widget>[
              Positioned.fill(
                child: Image(image: desktop, fit: BoxFit.contain),
              ),
              Positioned.fill(child: body(context, size.width < 520)),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.runAsync(
    () => precacheImage(desktop, tester.element(find.byType(Scaffold))),
  );
  await tester.pump(const Duration(milliseconds: 400));
  // The desktop's panel hangs under the faces once they're laid out.
  await tester.pump(const Duration(milliseconds: 400));
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('shots/together_${name}_${size.width.toInt()}.png'),
  );
}

/// The session's bar as the app lays it out: Watching and the faces beside
/// the name, then the buttons.
Widget _bar(
  BuildContext context,
  bool narrow,
  TogetherPeople p, {
  Key? facesKey,
}) {
  final l = context.l10n;
  final why = togetherWatchingText(l, p);
  final badges = <Widget>[
    if (why != null) WatchingChip(why: why, onTap: () {}),
    TogetherFaces(key: facesKey, people: p, onTap: () {}),
  ];
  IconButton b(IconData i, {bool on = false}) =>
      IconButton(onPressed: () {}, isSelected: on, icon: Icon(i));
  return SessionToolbar(
    hostLabel: _host,
    live: true,
    touch: narrow,
    badge: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final (i, w) in badges.indexed) ...<Widget>[
          if (i > 0) const SizedBox(width: Tk.s1),
          w,
        ],
      ],
    ),
    actions: narrow
        ? <Widget>[b(PsIcons.option), b(PsIcons.dotsThreeVertical)]
        : <Widget>[
            b(PsIcons.squareSplitHorizontal),
            b(PsIcons.arrowsIn),
            b(PsIcons.cornersOut),
            b(PsIcons.option),
            b(PsIcons.scribble),
            b(PsIcons.chatCircle),
            b(PsIcons.dotsThreeVertical),
          ],
  );
}

/// The picture's named pointers: Sam's tag (in control) by the computer's
/// own pointer, and the guest's arrow.
Widget _pointers(TogetherPeople p) {
  final shown = togetherPointersShown(p, const <int, TogetherPointer>{
    1: TogetherPointer(0.46, 0.38, 0),
    2: TogetherPointer(0.62, 0.55, 0),
    3: TogetherPointer(0.30, 0.60, 0),
  }, inPicture: false);
  return LayoutBuilder(
    builder: (context, box) {
      // The picture's own rect within the stack (16:9, contained).
      final w = box.maxWidth, h = box.maxHeight;
      final pw = w / h > 16 / 9 ? h * 16 / 9 : w;
      final ph = pw * 9 / 16;
      final rect = Rect.fromLTWH((w - pw) / 2, (h - ph) / 2, pw, ph);
      return Stack(
        children: <Widget>[
          // The computer's own pointer, where the one in control has it.
          if (p.control != null && p.control != p.you)
            Positioned(
              left: rect.left + 0.46 * pw,
              top: rect.top + 0.38 * ph,
              child: const Icon(PsIcons.cursor, size: 18, color: Colors.white),
            ),
          Positioned.fromRect(
            rect: rect,
            child: TogetherPointersView(pointers: shown, now: () => 1000),
          ),
        ],
      );
    },
  );
}

Widget _scene(
  BuildContext context,
  bool narrow,
  TogetherPeople p, {
  bool ask = false,
  bool sheet = false,
  TogetherInvite invite = TogetherInvite.hidden,
}) {
  final facesKey = GlobalKey();
  final a = togetherAsking(p);
  final panel = TogetherPeoplePanel(
    host: _host,
    people: p,
    invite: invite,
    onInvite: () {},
    onAction: (_, _) {},
  );
  return Stack(
    children: <Widget>[
      Positioned.fill(child: _pointers(p)),
      Positioned(
        top: Tk.s2,
        left: 0,
        right: 0,
        child: Center(child: _bar(context, narrow, p, facesKey: facesKey)),
      ),
      if (ask && a != null)
        Positioned(
          top: Tk.s2 + 60,
          left: Tk.s4,
          right: Tk.s4,
          child: Center(
            child: TogetherAskCard(
              name: a.name,
              color: togetherColor(p.byId(a.id)!.color),
              wide: !narrow,
              onNotNow: () {},
              onGive: () {},
            ),
          ),
        ),
      if (sheet)
        Positioned.fill(
          child: narrow
              ? TogetherSheet(onClose: () {}, child: panel)
              : _Anchored(facesKey: facesKey, child: panel),
        ),
    ],
  );
}

/// The desktop's panel, hung under the faces once they're laid out.
class _Anchored extends StatefulWidget {
  const _Anchored({required this.facesKey, required this.child});
  final GlobalKey facesKey;
  final Widget child;

  @override
  State<_Anchored> createState() => _AnchoredState();
}

class _AnchoredState extends State<_Anchored> {
  Rect? _at;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box =
          widget.facesKey.currentContext?.findRenderObject() as RenderBox?;
      final me = context.findRenderObject() as RenderBox?;
      if (box == null || me == null) return;
      setState(
        () => _at = box.localToGlobal(Offset.zero, ancestor: me) & box.size,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final at = _at;
    if (at == null) return const SizedBox.shrink();
    return TogetherPopover(anchor: at, onClose: () {}, child: widget.child);
  }
}

Widget _inUse(List<String> said) => Stack(
  children: <Widget>[
    const Positioned.fill(child: ColoredBox(color: Color(0x99000000))),
    Center(
      child: AgentAuthDialog(
        host: _host,
        auth: ValueNotifier<AgentAuthState?>((
          state: 'busy',
          methods: said,
          code: '',
        )),
        onPair: () {},
        onPairCode: (_) {},
        onOnce: () {},
        onPassword: (_, _) {},
        onCode: (_) {},
        onTake: () {},
        onJoin: () {},
        onBusyCancel: () {},
      ),
    ),
  ],
);

void main() {
  setUpAll(loadFonts);

  for (final size in <Size>[_phone, _desk]) {
    final w = size.width.toInt();
    testWidgets('in use, join $w', (t) async {
      await _render(
        t,
        'inuse_join',
        size,
        (_, _) => _inUse(<String>['Sam Rivera', 'joinable']),
      );
    });
    testWidgets('in use, join or take over $w', (t) async {
      await _render(
        t,
        'inuse_take',
        size,
        (_, _) => _inUse(<String>['Sam Rivera', 'joinable', 'manage']),
      );
    });
    testWidgets('in use, full $w', (t) async {
      await _render(
        t,
        'inuse_full',
        size,
        (_, _) => _inUse(<String>['Sam Rivera', 'joinable', 'locked']),
      );
    });
    testWidgets('in use, one helper $w', (t) async {
      await _render(
        t,
        'inuse_one',
        size,
        (_, _) => _inUse(<String>['Sam Rivera', 'one']),
      );
    });
    testWidgets('watching, with named pointers $w', (t) async {
      await _render(t, 'watching', size, (c, n) => _scene(c, n, _room(you: 2)));
    });
    testWidgets('in control, asked $w', (t) async {
      await _render(
        t,
        'control_ask',
        size,
        (c, n) => _scene(c, n, _room(you: 1, asks: const <int>[2]), ask: true),
      );
    });
    testWidgets('people, in control with an ask $w', (t) async {
      await _render(
        t,
        'people_control',
        size,
        (c, n) => _scene(
          c,
          n,
          _room(you: 1, asks: const <int>[2]),
          sheet: true,
          invite: TogetherInvite.none,
        ),
      );
    });
    testWidgets('people, watching $w', (t) async {
      await _render(
        t,
        'people_watching',
        size,
        (c, n) => _scene(
          c,
          n,
          _room(you: 2, asks: const <int>[2]),
          sheet: true,
          invite: TogetherInvite.none,
        ),
      );
    });
    testWidgets('people, owner watching $w', (t) async {
      await _render(
        t,
        'people_owner',
        size,
        (c, n) => _scene(
          c,
          n,
          _room(you: 2, manage: true),
          sheet: true,
          invite: TogetherInvite.make,
        ),
      );
    });
    // A help session, this helper in control: Hand Over to the other
    // helper, and Invite a Helper.
    testWidgets('people, help session $w', (t) async {
      await _render(
        t,
        'people_help',
        size,
        (c, n) => _scene(
          c,
          n,
          _room(you: 1, manage: true, help: true),
          sheet: true,
          invite: TogetherInvite.make,
        ),
      );
    });
  }
}
