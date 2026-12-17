import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/forward/forward_logic.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  test('what the computer says decides whether forwards are offered', () {
    expect(forwardOffered('local'), isTrue);
    expect(forwardOffered('lan'), isTrue);
    for (final no in <String?>['off', 'rights', 'help', null]) {
      expect(forwardOffered(no), isFalse, reason: '$no');
    }
    expect(forwardOthers('lan'), isTrue);
    expect(forwardOthers('local'), isFalse);
    // Never in a help session; an agent from before it is told to update.
    expect(forwardShown('help'), isFalse);
    expect(forwardShown(null), isTrue);
    expect(forwardShown('rights'), isTrue);
    // Nor for a phone, as the browser viewer's.
    expect(forwardShown('local', osId: 'android'), isFalse);
    expect(forwardShown('local', osId: 'windows'), isTrue);
  });

  test('Open in Browser for the ports web pages are usually on', () {
    for (final p in <int>[80, 443, 3000, 8080, 8443, 9090]) {
      expect(looksLikeWeb(p), isTrue, reason: '$p');
    }
    for (final p in <int>[22, 3389, 5432, 5900, 6379]) {
      expect(looksLikeWeb(p), isFalse, reason: '$p');
    }
    expect(forwardUrl(8080, 8080), 'http://127.0.0.1:8080/');
    expect(forwardUrl(8443, 443), 'https://127.0.0.1:8443/');
    expect(forwardAddress(15432), '127.0.0.1:15432');
  });

  test('targets read as they are reached', () {
    expect(forwardTarget('localhost', 8080), 'localhost:8080');
    expect(forwardTarget('::1', 8080), '[::1]:8080');
    expect(forwardTarget('[::1]', 8080), '[::1]:8080');
    expect(forwardTarget(' 192.0.2.20 ', 5432), '192.0.2.20:5432');
    expect(isThisComputer('localhost'), isTrue);
    expect(isThisComputer('127.0.0.1'), isTrue);
    expect(isThisComputer('::1'), isTrue);
    expect(isThisComputer('192.0.2.20'), isFalse);
    expect(isThisComputer('localhost.example.com'), isFalse);
  });

  test('ports as typed', () {
    expect(parsePort('8080'), 8080);
    expect(parsePort(' 1 '), 1);
    expect(parsePort('65535'), 65535);
    for (final bad in <String>['', '0', '65536', '-1', 'http', '80a']) {
      expect(parsePort(bad), isNull, reason: bad);
    }
  });

  test('Recent keeps the newest first, once each, and no more than six', () {
    var recent = <RecentForward>[];
    for (var p = 1; p <= 8; p++) {
      recent = rememberForward(recent, RecentForward(host: 'localhost', port: 8000 + p));
    }
    expect(recent.length, recentForwardsKept);
    expect(recent.first.port, 8008);
    recent = rememberForward(recent, const RecentForward(host: 'LOCALHOST', port: 8005, local: 18005));
    expect(recent.first, const RecentForward(host: 'localhost', port: 8005));
    expect(recent.first.local, 18005);
    expect(recent.where((r) => r.port == 8005).length, 1);
    expect(RecentForward.fromJson(recent.first.toJson()), recent.first);
    expect(RecentForward.fromJson(<String, Object?>{'host': 1}), isNull);
  });

  testWidgets('every word the computer says has the app\'s words', (tester) async {
    late AppLocalizations l;
    await tester.pumpWidget(
      Localizations(
        locale: const Locale('en'),
        delegates: AppLocalizations.localizationsDelegates,
        child: Builder(
          builder: (context) {
            l = context.l10n;
            return const SizedBox();
          },
        ),
      ),
    );
    const host = 'WIN-DESKTOP';
    expect(forwardWhyText(l, 'update', host), 'Update the agent on WIN-DESKTOP for port forwarding.');
    expect(forwardWhyText(l, 'rights', host), "Only the computer's owner or an admin can forward ports.");
    expect(forwardWhyText(l, 'in-use', host, port: 8080), 'Port 8080 is in use on this device. Choose another.');
    expect(forwardWhyText(l, 'others', host), contains('Allow Forwarding to Other Computers'));
    expect(forwardWhyText(l, 'off', host), contains('Allow Port Forwarding'));
    expect(forwardWhyText(l, 'limit', host), "That's as much as WIN-DESKTOP forwards for you at once. Stop a forward, or wait a minute, and try again.");
    for (final w in <String>['help', 'blocked', 'unknown', 'refused', 'ended', "the computer didn't answer"]) {
      expect(forwardWhyText(l, w, host), isNot(w), reason: w);
    }
  });
}
