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
];

void main() {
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
