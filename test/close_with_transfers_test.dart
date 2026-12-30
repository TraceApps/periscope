// Closing a session whose files are on their way asks first (its tab's
// close button and Disconnect, not only Back), and only then.
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/files/files_home.dart';
import 'package:periscope/features/files/transfers_going.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/session/remote_session_screen.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

void main() {
  test('only the session whose files are going', () {
    final screen = Object();
    var going = true;
    TransfersGoing.add(screen, hostId: 'a', overSession: false, going: () => going);
    expect(TransfersGoing.on('a', overSession: false), isTrue);
    expect(TransfersGoing.on('a', overSession: true), isFalse);
    expect(TransfersGoing.on('b', overSession: false), isFalse);
    going = false;
    expect(TransfersGoing.on('a', overSession: false), isFalse);
    going = true;
    TransfersGoing.remove(screen);
    expect(TransfersGoing.on('a', overSession: false), isFalse);
  });

  testWidgets('Stop and Leave leaves, Cancel stays', (tester) async {
    bool? said;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => said = await confirmStopTransfers(context),
            child: const Text('close'),
          ),
        ),
      ),
    );
    for (final (button, leaves) in <(String, bool)>[('Cancel', false), ('Stop and Leave', true)]) {
      await tester.tap(find.text('close'));
      await tester.pumpAndSettle();
      expect(find.text('Stop Transfers?'), findsOneWidget);
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(said, leaves);
    }
  });

  test('an SSH host with no username has no stray @ in Files', () {
    const h = Host(id: 'a', label: 'A', address: '192.0.2.10', protocol: Protocol.ssh, port: 22);
    expect(filesHostLine(h), h.endpoint);
    expect(filesHostLine(h.copyWith(username: 'sam')), 'sam@${h.endpoint}');
  });

  test('ended from the server is said apart from ended at the computer', () {
    final l = lookupAppLocalizations(const Locale('en'));
    const ended = 'the computer ended the session: ended';
    String words(String why, {bool helped = false}) => sessionEndedWords(l, why, 'OFFICE-PC', helped: helped);
    expect(words(ended), 'The session on OFFICE-PC was ended from the server.');
    expect(words('the computer ended the session: stopped'), 'The session was ended on OFFICE-PC.');
    expect(words(ended, helped: true), 'The session was ended on OFFICE-PC.');
  });
}
