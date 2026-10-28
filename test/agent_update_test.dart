// What a computer's card says while its agent is behind, as the web
// console's agentBadge says it (web tests/updates.test.mjs, same cases).
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/agent_update.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';

void main() {
  final l = AppLocalizationsEn();

  ({String text, String? tip, AgentBadgeAction? action})? badge({
    String agent = 'behind',
    bool online = true,
    String? viewer,
    String? version = '1.0.0-dev13',
    Map<String, Object?>? update,
    bool admin = false,
    bool updating = false,
  }) => agentBadge(
    l,
    agent: agent,
    online: online,
    viewer: viewer,
    version: version,
    update: update,
    admin: admin,
    updating: updating,
  );

  test('a current agent has no badge', () {
    expect(badge(agent: 'current', admin: true), isNull);
  });

  test('an admin gets Update, with the version it has', () {
    expect(badge(admin: true), (
      text: 'Update Agent',
      tip: 'Update Periscope Agent (Now 1.0.0-dev13)',
      action: AgentBadgeAction.update,
    ));
    expect(badge(admin: true, version: null), (
      text: 'Update Agent',
      tip: 'Update Periscope Agent',
      action: AgentBadgeAction.update,
    ));
  });

  test('anyone else sees Out of Date, and who can update it', () {
    expect(badge(), (
      text: 'Out of Date',
      tip: 'An admin can update it.',
      action: null,
    ));
    expect(badge(admin: true, online: false), (
      text: 'Out of Date',
      tip: "It can be updated when it's online.",
      action: null,
    ));
  });

  test('pressed a moment ago: Updating, after the session when someone is '
      'in it', () {
    expect(badge(admin: true, updating: true), (
      text: 'Updating…',
      tip: null,
      action: null,
    ));
    expect(badge(admin: true, updating: true, viewer: 'Jo'), (
      text: 'Updating after the session…',
      tip: null,
      action: null,
    ));
  });

  test('the agent saying how it goes, then a failure to try again', () {
    expect(
      badge(
        admin: true,
        update: <String, Object?>{'state': 'downloading', 'percent': 40},
      ),
      (text: 'Downloading the update 40%', tip: null, action: null),
    );
    expect(
      badge(
        admin: true,
        updating: true,
        update: <String, Object?>{
          'state': 'failed',
          'detail': 'No space left.',
        },
      ),
      (
        text: 'Update Failed: Try Again',
        tip: 'No space left. Click to try again.',
        action: AgentBadgeAction.retry,
      ),
    );
    // Someone who isn't an admin reads the failure, with nothing to press.
    expect(
      badge(
        update: <String, Object?>{
          'state': 'failed',
          'detail': 'No space left.',
        },
      ),
      (text: 'Update failed', tip: null, action: null),
    );
  });

  test('an update runs while the agent says so, or just after it was asked '
      'for', () {
    expect(updateRunning(null), isFalse);
    expect(updateRunning(null, updating: true), isTrue);
    expect(updateRunning(<String, Object?>{'state': 'installing'}), isTrue);
    expect(
      updateRunning(<String, Object?>{'state': 'failed'}, updating: true),
      isFalse,
    );
  });

  test('progress words', () {
    expect(
      updateStatus(l, <String, Object?>{'state': 'sent'})!.text,
      'Update sent, waiting for it to start…',
    );
    expect(updateStatus(l, null), isNull);
  });
}
