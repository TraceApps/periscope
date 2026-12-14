// Invite a Helper links read the same as the web console reads them
// (design/helper-invite-cases.json, web/tests/helper-invite.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/helper_invite_link.dart';

void main() {
  final cases =
      jsonDecode(File('design/helper-invite-cases.json').readAsStringSync())
          as Map<String, Object?>;

  test('a link read, on its own or in a message', () {
    for (final c in cases['parse']! as List) {
      final given = (c as List)[0] as String;
      final want = c[1] as Map?;
      final got = HelperInviteLink.parse(given);
      expect(
        got == null
            ? null
            : <String, Object>{'base': got.base, 'id': got.id, 'code': got.code},
        want,
        reason: given,
      );
    }
    expect(HelperInviteLink.parse(null), isNull);
  });

  test('this server, by any of its addresses', () {
    for (final c in cases['same']! as List) {
      final base = (c as List)[0] as String;
      final addresses = (c[1] as List).cast<String>();
      expect(
        HelperInviteLink.sameServer(base, addresses),
        c[2],
        reason: '$base $addresses',
      );
    }
  });

  test("what's shown for the server's answer", () {
    for (final c in cases['outcome']! as List) {
      final answer = (c as List)[0] as Map;
      expect(
        InviteOutcome.of(
          status: answer['status'] as int?,
          missing: answer['missing'] as bool,
        ).name,
        c[1],
        reason: '$answer',
      );
    }
  });
}
