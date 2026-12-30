// The agent's browser viewer can't read the app's strings (it's one page
// the agent serves), so its English is written out there. These keys must
// read word for word as the app's (lib/l10n/app_en.arb): a change on one
// side that isn't made on the other fails here.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const List<String> sharedWords = <String>[
  // The More menu.
  'sessionTakeControl',
  'sessionViewOnly',
  'sessionCaptureMouse',
  'sessionReleaseMouse',
  // Connect to: the ways in, and waiting for someone there.
  'agentAuthOnce',
  'agentAuthOnceBody',
  'agentAuthPassword',
  'agentAuthPasswordBody',
  'agentAuthCode',
  'agentAuthCodeBody',
  'agentAuthWaiting',
  'agentAuthCheckCode',
  'sessionCtrlAltDel',
  'sessionTypeClipboard',
  'sessionBlockInput',
  'sessionUnblockInput',
  // Privacy Mode.
  'sessionPrivacyMode',
  'privacyChip',
  'privacyConfirmTitle',
  'privacyConfirmOk',
  'privacyEndedThere',
  'privacyShowing',
  'privacyWhyWindows',
  'privacyWhyLinux',
  'privacyWhyOff',
  'privacyWhyRights',
  'sessionCopyRemoteClipboard',
  'fileClipSendFiles',
  'hostCardBrowseFiles',
  // Port Forwarding: in the app only, and the viewer says so.
  'sessionPortForwarding',
  'forwardAppOnly',
  // Remote Printing: More's row and a printout's card.
  'sessionRemotePrinting',
  'printedPrint',
  'printedSave',
  'sessionPictureInPicture',
  'sessionPhoneNotifications',
  'sessionPhoneQuickSettings',
  // Notices.
  'sessionViewOnlyOn',
  'sessionViewOnlyOff',
  'sessionScreenshotDownloaded',
  'sessionCantRecord',
  // Leaving while files are on their way.
  'filesLeaveTitle',
  'filesLeaveBody',
  'filesLeave',
  'sessionStageFirstPicture',
  'sessionVirtualDisplay',
  // Confirm Before Disconnecting.
  'sessionsDisconnectBody',
  'sessionsStay',
  // Transfers.
  'filesCanceled',
  'filesStopped',
  'filesStoppedThere',
  'filesFailed',
  'filesWaiting',
  'filesFoldersSkipped',
  // The ended page.
  'sessionDetails',
  // A file that would replace one: the question.
  'filesConflictTitle',
  'filesConflictRest',
  'filesReplace',
  'filesKeepBoth',
  'filesSkip',
  // A new name that's taken.
  'filesNameTaken',
  // Someone else watching, or taken over.
  'sessionConnectAnyway',
  'sessionConnectHere',
  'sessionUnanswered',
];

/// Strings with a name in them: the viewer writes its own (`${COMPUTER}`
/// where the app has `{host}`), so each stretch of words between the names
/// must be there.
const List<String> sharedPhrases = <String>[
  'sessionEndedFromServer',
  'sessionReconnected',
  'sessionRecordingNotSaved',
  // Remote Printing, naming the computer.
  'sessionRemotePrintingOn',
  'sessionRemotePrintingOff',
  'printWhyUpdate',
  'printWhyOff',
  'printWhySetup',
  'printWhyCups',
  'printWhyService',
  'printWhyOther',
  'printedTitle',
  'printedCouldntSave',
  'printedTooMany',
  'filesConflictBody',
  'filesConflictBodyFolder',
  'sessionInUseTitle',
  'sessionInUseBody',
  'sessionInUseNow',
  'sessionInUseWait',
  'agentAuthTitle',
  'agentReplaced',
  // An upload from the Files panel, through.
  'filesSentTo',
  // Privacy Mode, naming the computer (and the person, in its question).
  'privacyOn',
  'privacyOff',
  'privacyChipTip',
  'privacyConfirmBody',
  'privacyWhyService',
  'privacyWhyOther',
  'privacyWhyLayer',
  'privacyWhyInput',
  'privacyWhyUpdate',
];

void main() {
  test('a computer with no screen to share is said the same way everywhere', () {
    final arb = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync()) as Map<String, Object?>;
    final viewer = File('rust/crates/periscope-agent/src/viewer.html').readAsStringSync();
    final words = (arb['agentNoScreen']! as String).replaceFirst('{host}', r'${COMPUTER}');
    expect(viewer.contains('`$words`'), isTrue, reason: 'the viewer doesn\'t say "$words"');
    // The reason the app's session ends with is the one its screen looks for.
    final stream = File('rust/crates/periscope-stream/src/lib.rs').readAsStringSync();
    final screen = File('lib/features/session/remote_session_screen.dart').readAsStringSync();
    const reason = "the computer couldn't share its screen";
    expect(stream.contains('pub const NO_SCREEN: &str = "$reason";'), isTrue);
    expect(screen.contains('_agentNoScreen = "$reason";'), isTrue);
    // And the agent's message for it is the one the viewer reads.
    final wire = File('rust/crates/periscope-stream/src/wire.rs').readAsStringSync();
    expect(wire.contains('format!("e screen {}"'), isTrue);
    expect(viewer.contains("line === 'e screen'"), isTrue);
  });

  test('the viewer says what the app says', () {
    final arb = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync()) as Map<String, Object?>;
    final viewer = File('rust/crates/periscope-agent/src/viewer.html').readAsStringSync();
    for (final key in sharedWords) {
      final words = arb[key] as String?;
      expect(words, isNotNull, reason: '$key is not in the app');
      expect(viewer.contains(words!), isTrue, reason: 'the viewer doesn\'t say "$words" ($key)');
    }
    for (final key in sharedPhrases) {
      final words = arb[key] as String?;
      expect(words, isNotNull, reason: '$key is not in the app');
      for (final part in words!.split(RegExp(r'\{[a-z]+\}'))) {
        if (part.trim().length < 2) continue;
        expect(viewer.contains(part), isTrue, reason: 'the viewer doesn\'t say "$part" ($key)');
      }
    }
  });

  test("an invite that doesn't work: the server says the app's words", () {
    final arb = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync()) as Map<String, Object?>;
    final server = File('rust/crates/periscope-server/src/helper_invite.rs').readAsStringSync();
    expect(server, contains('pub const GONE: &str = "${arb['helperInviteGone']}";'));
    expect(server, contains('pub const BAD_TITLE: &str = "${arb['helperInviteBadTitle']}";'));
  });
}
