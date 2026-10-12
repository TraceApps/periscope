import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/admin_screen.dart';
import 'package:periscope/l10n/l10n.dart';

// Where connections are relayed, worded as the web console's Server page
// (ServerSettings.svelte relayHost) words it.
void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  const server = 'https://remote.example.com';

  test('the address an admin set, as given', () {
    expect(
      relayText(l, <String, Object?>{
        'port': 28740,
        'address': 'relay.example.com:3478',
      }, server),
      'relay.example.com:3478',
    );
  });

  test(
    "none set: the server's own host and the relay's port, not 'relay only'",
    () {
      expect(
        relayText(l, <String, Object?>{'port': 28740, 'address': null}, server),
        'remote.example.com, port 28740',
      );
    },
  );

  test('relaying everything, for testing, is said too', () {
    expect(
      relayText(l, <String, Object?>{
        'port': 28740,
        'address': null,
        'only': true,
      }, server),
      'remote.example.com, port 28740\n${l.serverRelayOnly}',
    );
  });

  test('off', () => expect(relayText(l, null, server), l.adminAboutRelayOff));
}
