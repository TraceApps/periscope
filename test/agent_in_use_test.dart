import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/session/remote_session_screen.dart';
import 'package:periscope/features/session/widgets/agent_auth_dialog.dart';
import 'package:periscope/features/session/widgets/session_overlay.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';
import 'package:periscope/l10n/l10n.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: buildTheme(Brightness.dark),
  home: Scaffold(body: child),
);

void main() {
  // Someone else watching: the person is asked before taking over, in the
  // words the browser viewer and the web console use, and only Connect
  // Anyway takes it.
  testWidgets('In Use asks before taking over', (t) async {
    var took = 0;
    final auth = ValueNotifier<AgentAuthState?>((
      state: 'busy',
      methods: <String>['Alex (Chrome on Linux)'],
      code: '',
    ));
    await t.pumpWidget(
      _app(
        AgentAuthDialog(
          host: 'Desk',
          auth: auth,
          onPair: () {},
          onPairCode: (_) {},
          onOnce: () {},
          onPassword: (_, _) {},
          onCode: (_) {},
          onTake: () => took++,
          onJoin: () {},
          onBusyCancel: () {},
        ),
      ),
    );
    expect(find.text('Desk Is In Use'), findsOneWidget);
    expect(
      find.text(
        'Alex (Chrome on Linux) is connected to Desk. Connecting here ends their session.',
      ),
      findsOneWidget,
    );
    expect(took, 0);
    await t.tap(find.text('Connect Anyway'));
    expect(took, 1);
    // This device's other session: said as such, and it's Connect Here.
    auth.value = (state: 'busy', methods: <String>['Alex', 'same'], code: '');
    await t.pump();
    expect(find.text('Desk Is Already Open'), findsOneWidget);
    expect(find.text('Connect Here'), findsOneWidget);
    // One who may do less there waits: no way to take over.
    auth.value = (state: 'busy', methods: <String>['Alex', 'locked'], code: '');
    await t.pump();
    expect(find.text('Connect Anyway'), findsNothing);
    expect(find.textContaining("can't take over"), findsOneWidget);
  });

  // A phone or browser being helped takes one helper at a time: said so,
  // with Cancel and Connect Anyway (which ends the other helper's session).
  testWidgets('In Use for a phone or browser being helped', (t) async {
    var took = 0;
    final auth = ValueNotifier<AgentAuthState?>((
      state: 'busy',
      methods: <String>['Alex', 'one'],
      code: '',
    ));
    await t.pumpWidget(
      _app(
        AgentAuthDialog(
          host: 'Pixel 9',
          auth: auth,
          onPair: () {},
          onPairCode: (_) {},
          onOnce: () {},
          onPassword: (_, _) {},
          onCode: (_) {},
          onTake: () => took++,
          onJoin: () {},
          onBusyCancel: () {},
        ),
      ),
    );
    expect(find.text('Pixel 9 Is In Use'), findsOneWidget);
    expect(
      find.text(
        'Alex is helping on Pixel 9. A phone or browser being helped has one helper at a time, so connecting here ends their session.',
      ),
      findsOneWidget,
    );
    expect(find.text('Join'), findsNothing);
    expect(find.text('Take Over'), findsNothing);
    expect(
      t.getTopLeft(find.text('Connect Anyway')).dx,
      greaterThan(t.getTopLeft(find.text('Cancel')).dx),
    );
    await t.tap(find.text('Connect Anyway'));
    expect(took, 1);
  });

  // Handed over to another helper: said, over for good (no reconnecting by
  // itself), and Reconnect is the usual one.
  testWidgets('a session handed over says so, with Reconnect', (t) async {
    final l = AppLocalizationsEn();
    const handed = 'the computer ended the session: handed';
    expect(
      sessionTogetherEnded(l, handed, 'Desk'),
      'You handed Desk over. Your session ended.',
    );
    expect(
      sessionTogetherEnded(
        l,
        'the computer ended the session: removed',
        'Desk',
      ),
      l.sessionRemoved('Desk'),
    );
    expect(sessionTogetherEnded(l, 'timed out', 'Desk'), isNull);
    expect(sessionEndFinal(handed), isTrue);
    var again = 0;
    await t.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      _app(
        SessionStateOverlay(
          stage: SessionStage.ended,
          hostLabel: 'Desk',
          endpoint: '192.0.2.10:28740',
          detail: sessionTogetherEnded(l, handed, 'Desk')!,
          onReconnect: () => again++,
          onClose: () {},
        ),
      ),
    );
    expect(
      find.text('You handed Desk over. Your session ended.'),
      findsOneWidget,
    );
    expect(find.text('Connect Here'), findsNothing);
    await t.tap(find.text('Reconnect'));
    expect(again, 1);
  });

  // Together: Join (primary, last), Take Over only for its owner or an
  // admin (with what it does said), and a full computer only waits.
  testWidgets('In Use offers Join, and Take Over to who manages it', (t) async {
    var took = 0, joined = 0;
    final auth = ValueNotifier<AgentAuthState?>((
      state: 'busy',
      methods: <String>['Sam Rivera', 'joinable'],
      code: '',
    ));
    await t.pumpWidget(
      _app(
        AgentAuthDialog(
          host: 'DESK-OFFICE',
          auth: auth,
          onPair: () {},
          onPairCode: (_) {},
          onOnce: () {},
          onPassword: (_, _) {},
          onCode: (_) {},
          onTake: () => took++,
          onJoin: () => joined++,
          onBusyCancel: () {},
        ),
      ),
    );
    expect(find.text('DESK-OFFICE Is In Use'), findsOneWidget);
    expect(find.textContaining('Join to watch with them'), findsOneWidget);
    expect(find.text('Take Over'), findsNothing);
    expect(find.text('Connect Anyway'), findsNothing);
    // Cancel first, Join last.
    final cancelX = t.getTopLeft(find.text('Cancel')).dx;
    expect(t.getTopLeft(find.text('Join')).dx, greaterThan(cancelX));
    await t.tap(find.text('Join'));
    await t.pump();
    expect(joined, 1);
    // Sent: not twice.
    await t.tap(find.text('Join'));
    expect(joined, 1);

    auth.value = (
      state: 'busy',
      methods: <String>['Sam Rivera', 'joinable', 'manage'],
      code: '',
    );
    await t.pump();
    expect(
      find.text('Take Over gives you control at once. Nobody is disconnected.'),
      findsOneWidget,
    );
    final takeX = t.getTopLeft(find.text('Take Over')).dx;
    expect(takeX, greaterThan(t.getTopLeft(find.text('Cancel')).dx));
    expect(t.getTopLeft(find.text('Join')).dx, greaterThan(takeX));

    auth.value = (
      state: 'busy',
      methods: <String>['Sam Rivera', 'joinable', 'locked'],
      code: '',
    );
    await t.pump();
    expect(
      find.textContaining('as many people on it as it can take'),
      findsOneWidget,
    );
    expect(find.text('Join'), findsNothing);
    expect(find.text('Take Over'), findsNothing);
    expect(took, 0);
  });

  // A password sent, then someone else is watching: the question's buttons
  // work (they stayed greyed out, as if the password were still on its way).
  testWidgets('after a password, In Use can still be answered', (t) async {
    var took = 0;
    var canceled = 0;
    final auth = ValueNotifier<AgentAuthState?>((
      state: 'ask',
      methods: <String>['password'],
      code: '',
    ));
    await t.pumpWidget(
      _app(
        AgentAuthDialog(
          host: 'Desk',
          auth: auth,
          onPair: () {},
          onPairCode: (_) {},
          onOnce: () {},
          onPassword: (_, _) {},
          onCode: (_) {},
          onTake: () => took++,
          onJoin: () {},
          onBusyCancel: () => canceled++,
        ),
      ),
    );
    await t.tap(find.text('Password'));
    await t.pump();
    await t.enterText(find.byType(TextField), 'hunter2');
    await t.tap(find.text('Connect'));
    await t.pump();
    auth.value = (state: 'busy', methods: <String>['Alex'], code: '');
    await t.pump();
    await t.tap(find.text('Connect Anyway'));
    expect(took, 1);
    // Cancel: not connected, and the session ends with Connect Here.
    auth.value = (state: 'busy', methods: <String>['Alex'], code: '');
    await t.pump();
    await t.tap(find.text('Cancel'));
    expect(canceled, 1);
  });

  // Taken over by another: the ended page offers Connect Here, not
  // Reconnect (which would read as trying the same thing again).
  testWidgets('a session taken over offers Connect Here', (t) async {
    var again = 0;
    await t.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      _app(
        SessionStateOverlay(
          stage: SessionStage.ended,
          hostLabel: 'Desk',
          endpoint: '192.0.2.10:28740',
          detail: 'Another device connected to Desk.',
          againLabel: 'Connect Here',
          onReconnect: () => again++,
          onClose: () {},
        ),
      ),
    );
    expect(find.text('Reconnect'), findsNothing);
    await t.tap(find.text('Connect Here'));
    expect(again, 1);
  });
}
