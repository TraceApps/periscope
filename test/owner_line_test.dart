// Whose a card's computer or host is, as the web console's owner.js says
// it (web tests/owner.test.mjs, same cases).
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/data/owner_line.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';

void main() {
  final l = AppLocalizationsEn();

  test("a server computer: help session, shared with me, an admin's view, "
      'mine shared', () {
    expect(
      computerOwnerLine(l, temporary: true, owner: 'Jo'),
      'Help session for Jo',
    );
    expect(
      computerOwnerLine(l, mine: false, manage: false, owner: 'Jo'),
      'Shared by Jo',
    );
    expect(computerOwnerLine(l, mine: false, owner: 'Jo'), 'Belongs to Jo');
    expect(
      computerOwnerLine(l, sharedWith: 1, owner: 'Me'),
      'Shared with 1 person',
    );
    expect(
      computerOwnerLine(l, sharedWith: 3, owner: 'Me'),
      'Shared with 3 people',
    );
    expect(computerOwnerLine(l, owner: 'Me'), isNull);
  });

  test('a saved host: shared with me, mine with everyone or people', () {
    expect(hostOwnerLine(l, sharedBy: 'Jo'), 'Shared by Jo');
    expect(hostOwnerLine(l, everyone: true, people: 2), 'Shared with everyone');
    expect(hostOwnerLine(l, people: 2), 'Shared with 2 people');
    expect(hostOwnerLine(l, sharedOut: true), 'Shared');
    expect(hostOwnerLine(l), isNull);
  });
}
