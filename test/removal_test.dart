// The same cases as web/tests/removal.test.mjs: Remove Person says the same
// in the app and the web console.
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/removal.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';

void main() {
  final l = AppLocalizationsEn();

  test('removing someone says what becomes yours and what stops working', () {
    expect(
      removalLines(l, {'computers': 0, 'deploy_keys': 0, 'invites': 0, 'reset_links': 0, 'share_links': 0}),
      ["They're signed out and their account is deleted."],
    );
    expect(removalLines(l, {'computers': 1, 'deploy_keys': 1, 'invites': 1, 'reset_links': 1, 'share_links': 1}), [
      "They're signed out and their account is deleted.",
      'Their computer becomes yours.',
      'Their deploy key is revoked, so install links made with it stop working.',
      "The invite they sent that hasn't been taken up stops working.",
      'The reset link they made for someone else stops working.',
      'Their share link stops working, and whoever is connected through it is disconnected.',
    ]);
    expect(removalLines(l, {'computers': 12, 'deploy_keys': 2, 'invites': 3, 'reset_links': 5, 'share_links': 4}), [
      "They're signed out and their account is deleted.",
      'Their 12 computers become yours.',
      'Their 2 deploy keys are revoked, so install links made with them stop working.',
      "The 3 invites they sent that haven't been taken up stop working.",
      'The 5 reset links they made for others stop working.',
      'Their 4 share links stop working, and whoever is connected through one is disconnected.',
    ]);
    // An older server, with no counts.
    expect(removalLines(l, null), ["They're signed out and deleted. Their computers become yours."]);
  });
}
