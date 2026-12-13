import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/session/together_logic.dart';
import 'package:periscope/features/session/together_words.dart';
import 'package:periscope/features/session/widgets/together_view.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';
import 'package:periscope/l10n/l10n.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: buildTheme(Brightness.dark),
  home: Scaffold(body: child),
);

TogetherPeople _room({
  int you = 2,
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
      color: '#ff9f5f',
      control: true,
      active: true,
      device: 'Chrome on Windows',
    ),
    TogetherPerson(id: 2, name: 'Jodie', color: '#5fb4ff', control: true),
    TogetherPerson(
      id: 3,
      name: 'Guest (link Desk)',
      color: '#c58bff',
      guest: true,
    ),
  ],
);

void main() {
  final l = AppLocalizationsEn();

  test('the agent\'s Busy words are its flags', () {
    expect(togetherBusyFlags(<String>['Sam']), 0);
    expect(togetherBusyFlags(<String>['Sam', 'same']), 1);
    expect(togetherBusyFlags(<String>['Sam', 'joinable', 'locked']), 6);
    expect(togetherBusyFlags(<String>['Sam', 'joinable', 'manage']), 12);
    expect(togetherBusyFlags(<String>['Sam', 'one']), 16);
    // The name is never a word, whatever it is.
    expect(togetherBusyFlags(<String>['manage']), 0);
  });

  test('notices close together are said as one, in words', () {
    final pending = <TogetherPending>[];
    pending.add(
      const TogetherPending('togetherJoined', <String, String>{
        'who': 'Sam',
      }, 1000),
    );
    expect(togetherNoticeNow(l, pending, 1000), 'Sam joined');
    pending.add(
      const TogetherPending('togetherJoined', <String, String>{
        'who': 'Jodie',
      }, 1500),
    );
    expect(togetherNoticeNow(l, pending, 1500), 'Sam and Jodie joined');
    pending.add(
      const TogetherPending('togetherJoined', <String, String>{
        'who': 'Ana',
      }, 1900),
    );
    pending.add(
      const TogetherPending('togetherJoined', <String, String>{
        'who': 'Lee',
      }, 2000),
    );
    expect(
      togetherNoticeNow(l, pending, 2000),
      'Sam, Jodie and 2 more joined',
    );
    // Long after: alone again, and the old ones let go.
    pending.add(
      const TogetherPending('togetherLeft', <String, String>{
        'who': 'Ana',
      }, 60000),
    );
    expect(togetherNoticeNow(l, pending, 60000), 'Ana left');
    expect(pending, hasLength(1));
  });

  test('every notice key has words', () {
    for (final key in <String>[
      'togetherJoined',
      'togetherLeft',
      'togetherLeftNobody',
      'togetherGivenYou',
      'togetherGivenAway',
      'togetherGiven',
      'togetherTakenYou',
      'togetherTakenFromYou',
      'togetherTaken',
      'togetherReleasedYou',
      'togetherReleased',
      'togetherDeclined',
      'togetherUnanswered',
      'togetherRemoved',
      'togetherLocalMouse',
      'togetherLocalKeyboard',
      'togetherWatchingWhy',
      'togetherWatchingNobody',
    ]) {
      expect(
        togetherText(l, key, const <String, String>{
          'who': 'A',
          'by': 'B',
          'name': 'C',
        }),
        isNotEmpty,
        reason: key,
      );
    }
    expect(
      togetherWatchingText(l, _room()),
      "You're watching. Sam Rivera is in control.",
    );
    expect(togetherWatchingText(l, _room(you: 1)), isNull);
  });

  test('ink is dark on light colors, white on dark ones', () {
    expect(togetherInk(togetherColor('#ffd84d')), const Color(0xFF14161A));
    expect(togetherInk(togetherColor('#2a4bd7')), const Color(0xFFFFFFFF));
    expect(togetherColor('nonsense'), const Color(0xFF5FB4FF));
  });

  test('Invite: made by who manages it, off for others, none off a server', () {
    expect(
      togetherInvite(
        fromServer: false,
        signedIn: true,
        manage: true,
        temporary: false,
      ),
      TogetherInvite.hidden,
    );
    expect(
      togetherInvite(
        fromServer: true,
        signedIn: true,
        manage: true,
        temporary: false,
      ),
      TogetherInvite.make,
    );
    expect(
      togetherInvite(
        fromServer: true,
        signedIn: true,
        manage: false,
        temporary: false,
      ),
      TogetherInvite.none,
    );
    expect(
      togetherInvite(
        fromServer: true,
        signedIn: true,
        manage: true,
        temporary: true,
      ),
      TogetherInvite.none,
    );
  });

  test('Invite a Helper: made by a helper there, off for others', () {
    TogetherInvite help({
      bool fromServer = true,
      bool signedIn = true,
      bool helper = true,
    }) => togetherInvite(
      fromServer: fromServer,
      signedIn: signedIn,
      // A help session's computer is temporary, and its device rights
      // don't decide: the agent's word for this viewer does.
      manage: false,
      temporary: true,
      help: true,
      helper: helper,
    );
    expect(help(), TogetherInvite.make);
    expect(help(helper: false), TogetherInvite.none);
    expect(help(signedIn: false), TogetherInvite.hidden);
    expect(help(fromServer: false), TogetherInvite.hidden);
  });

  test('the pointer goes 30 a second at most, the last too, and its leaving once', () {
    final s = TogetherPointSender();
    expect(s.gone(), isFalse);
    expect(s.move(0), 0);
    s.sent(0);
    // Too soon: the newest goes once it may.
    expect(s.move(20), 13);
    expect(s.move(34), 0);
    s.sent(34);
    expect(s.gone(), isTrue);
    expect(s.gone(), isFalse);
    expect(s.move(40), 0);
  });

  test('named pointers: not mine, the one in control as a tag, none in the picture', () {
    final at = <int, TogetherPointer>{
      1: const TogetherPointer(0.5, 0.5, 0),
      2: const TogetherPointer(0.1, 0.1, 0),
      3: const TogetherPointer(0.3, 0.6, 0),
      9: const TogetherPointer(0.3, 0.6, 0),
    };
    final shown = togetherPointersShown(_room(), at, inPicture: false);
    expect(shown.map((p) => p.id), <int>[1, 3]);
    expect(shown.first.arrow, isFalse);
    expect(shown.last.arrow, isTrue);
    expect(togetherPointersShown(_room(), at, inPicture: true), isEmpty);
  });

  testWidgets('the people sheet: rows, You, and each row\'s actions', (
    t,
  ) async {
    final did = <String>[];
    await t.pumpWidget(
      _app(
        TogetherPeoplePanel(
          host: 'DESK-OFFICE',
          people: _room(),
          invite: TogetherInvite.none,
          onAction: (a, p) => did.add('$a ${p.id}'),
        ),
      ),
    );
    expect(find.text('On DESK-OFFICE'), findsOneWidget);
    expect(find.text('3 people'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(
      find.text('In control, Chrome on Windows', findRichText: true),
      findsOneWidget,
    );
    // Watching: ask for control; nobody to give or remove.
    await t.tap(find.text('Ask for Control'));
    expect(did, <String>['ask 2']);
    expect(find.text('Give Control'), findsNothing);
    expect(find.byTooltip('Remove'), findsNothing);
    // Invite is off, and says why.
    expect(
      t
          .widget<OutlinedButton>(
            find.byKey(const ValueKey<String>('together-invite')),
          )
          .onPressed,
      isNull,
    );
    expect(
      find.text(
        "You can't share DESK-OFFICE, so you can't invite anyone to it.",
      ),
      findsOneWidget,
    );

    // Asked: the button says so, and does nothing.
    await t.pumpWidget(
      _app(
        TogetherPeoplePanel(
          host: 'DESK-OFFICE',
          people: _room(asks: const <int>[2]),
          onAction: (a, p) => did.add('$a ${p.id}'),
        ),
      ),
    );
    expect(find.text('Asked'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('together-invite')), findsNothing);

    // In control: Stop Controlling, Give Control and Remove for the rest.
    did.clear();
    await t.pumpWidget(
      _app(
        TogetherPeoplePanel(
          host: 'DESK-OFFICE',
          people: _room(you: 1),
          onAction: (a, p) => did.add('$a ${p.id}'),
        ),
      ),
    );
    await t.tap(find.text('Stop Controlling'));
    await t.tap(find.text('Give Control'));
    await t.tap(find.byKey(const ValueKey<String>('together-remove-3')));
    expect(did, <String>['release 1', 'give 2', 'remove 3']);
  });

  testWidgets('a help session: Hand Over, and Invite a Helper', (t) async {
    final did = <String>[];
    var invited = 0;
    Widget panel(TogetherInvite invite) => _app(
      TogetherPeoplePanel(
        host: 'DESK-OFFICE',
        people: _room(you: 1, help: true, manage: true),
        invite: invite,
        onInvite: () => invited++,
        onAction: (a, p) => did.add('$a ${p.id}'),
      ),
    );
    await t.pumpWidget(panel(TogetherInvite.make));
    // In control: Hand Over to another helper who may control; not to a
    // guest.
    expect(
      find.byKey(const ValueKey<String>('together-hand-2')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('together-hand-3')), findsNothing);
    await t.tap(find.text('Hand Over'));
    expect(did, <String>['hand 2']);
    // The footer is Invite a Helper, not Invite.
    expect(find.text('Invite'), findsNothing);
    await t.tap(find.text('Invite a Helper'));
    expect(invited, 1);
    // Not a helper there: off, and says why.
    await t.pumpWidget(panel(TogetherInvite.none));
    expect(
      t
          .widget<OutlinedButton>(
            find.byKey(const ValueKey<String>('together-invite')),
          )
          .onPressed,
      isNull,
    );
    expect(
      find.text('Only a helper in this session can invite another.'),
      findsOneWidget,
    );
    // Not a help session: no Hand Over, and Invite as before.
    await t.pumpWidget(
      _app(
        TogetherPeoplePanel(
          host: 'DESK-OFFICE',
          people: _room(you: 1),
          invite: TogetherInvite.make,
          onAction: (a, p) {},
        ),
      ),
    );
    expect(find.text('Hand Over'), findsNothing);
    expect(find.text('Invite'), findsOneWidget);
  });

  testWidgets('Hand Over is asked first: Cancel, then Hand Over', (t) async {
    late BuildContext at;
    await t.pumpWidget(
      _app(
        Builder(
          builder: (context) {
            at = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    var answer = confirmHandOver(at, name: 'Jodie', host: 'DESK-OFFICE');
    await t.pumpAndSettle();
    expect(find.text('Hand Over to Jodie?'), findsOneWidget);
    expect(
      find.text(
        "Jodie gets control and keeps helping. You leave DESK-OFFICE, and the person you're helping stays connected.",
      ),
      findsOneWidget,
    );
    expect(
      t.getTopLeft(find.text('Hand Over')).dx,
      greaterThan(t.getTopLeft(find.text('Cancel')).dx),
    );
    // Not destructive: Hand Over has the focus, as the browser viewer's.
    expect(
      Focus.of(t.element(find.text('Hand Over'))).hasFocus,
      isTrue,
    );
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(await answer, isFalse);
    answer = confirmHandOver(at, name: 'Jodie', host: 'DESK-OFFICE');
    await t.pumpAndSettle();
    await t.tap(find.text('Hand Over'));
    await t.pumpAndSettle();
    expect(await answer, isTrue);
  });

  testWidgets('the ask card: Not Now, then Give Control', (t) async {
    final did = <String>[];
    await t.pumpWidget(
      _app(
        Center(
          child: TogetherAskCard(
            name: 'Jodie',
            color: togetherColor('#5fb4ff'),
            onNotNow: () => did.add('no'),
            onGive: () => did.add('give'),
          ),
        ),
      ),
    );
    expect(find.textContaining('asks for control'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('Give Control')).dx,
      greaterThan(t.getTopLeft(find.text('Not Now')).dx),
    );
    await t.tap(find.text('Not Now'));
    await t.tap(find.text('Give Control'));
    expect(did, <String>['no', 'give']);
  });

  testWidgets('the ask card arrives as a dialog does, at once when calm', (t) async {
    Widget card({bool calm = false}) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildTheme(Brightness.dark),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: calm),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: TogetherAskCard(
            name: 'Jodie',
            color: togetherColor('#5fb4ff'),
            onNotNow: () {},
            onGive: () {},
          ),
        ),
      ),
    );
    Iterable<Opacity> fading() => t.widgetList<Opacity>(
      find.byKey(const ValueKey<String>('together-ask-motion')),
    );
    await t.pumpWidget(card());
    await t.pump(const Duration(milliseconds: 60));
    expect(fading().single.opacity, inExclusiveRange(0, 1));
    await t.pumpAndSettle();
    expect(fading().single.opacity, 1);
    // As wide as the browser viewer's, 520 at most.
    expect(t.getSize(find.byKey(const ValueKey<String>('together-ask'))).width, lessThanOrEqualTo(520));
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(card(calm: true));
    expect(fading(), isEmpty);
  });

  testWidgets('faces: in control first, +N past three, a tap opens', (t) async {
    var opened = 0;
    final room = TogetherPeople(
      you: 2,
      control: 4,
      manage: false,
      people: <TogetherPerson>[
        for (var i = 1; i <= 5; i++) TogetherPerson(id: i, name: 'P$i'),
      ],
    );
    await t.pumpWidget(
      _app(
        Center(
          child: TogetherFaces(people: room, onTap: () => opened++),
        ),
      ),
    );
    expect(find.text('+2'), findsOneWidget);
    expect(find.text('P'), findsNWidgets(3));
    await t.tap(find.byType(TogetherFaces));
    expect(opened, 1);
    // One person on: no faces at all.
    await t.pumpWidget(
      _app(
        TogetherFaces(
          people: const TogetherPeople(
            you: 1,
            control: 1,
            manage: false,
            people: <TogetherPerson>[TogetherPerson(id: 1, name: 'Me')],
          ),
          onTap: () {},
        ),
      ),
    );
    expect(find.text('M'), findsNothing);
  });
}
