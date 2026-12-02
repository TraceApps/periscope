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
  'sessionCtrlAltDel',
  'sessionTypeClipboard',
  'sessionBlockInput',
  'sessionUnblockInput',
  'sessionCopyRemoteClipboard',
  'fileClipSendFiles',
  'hostCardBrowseFiles',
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
  // The ended page.
  'sessionDetails',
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
  });
}
