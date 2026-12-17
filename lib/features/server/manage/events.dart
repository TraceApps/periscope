import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import 'recordings.dart' show prunedArgs, recordingWhy, savedArgs;
import 'signed_in.dart';

/// What an activity entry says, its icon, and whether it's a warning.
class EventLine {
  const EventLine(this.icon, this.text, {this.warn = false});
  final IconData icon;
  final String text;
  final bool warn;
}

/// How long, as Activity says it ("15 min"), for the Session Report too.
String eventDuration(AppLocalizations l, int s) => _duration(l, s);

String _duration(AppLocalizations l, int s) {
  if (s < 60) return l.evSeconds(s);
  if (s < 3600) return l.evMinutes((s / 60).round());
  final h = s ~/ 3600;
  final m = ((s % 3600) / 60).round();
  return m > 0 ? l.evHoursMinutes(h, m) : l.evHours(h);
}

String _role(AppLocalizations l, Object? r) =>
    r == 'admin' ? l.evRoleAdmin : l.evRoleMember;

/// Words for an entry of the server's activity log (the same entries the
/// web console words), from [e] as the server sends it. [device] stands in
/// for the computer's name where the entry doesn't carry one (a computer's
/// own history).
EventLine describeEvent(
  AppLocalizations l,
  Map<String, Object?> e, {
  String? device,
}) {
  // A detail of an unexpected shape (a list sent as text, an older or newer
  // server's) never takes the whole page down: the entry reads as one
  // nobody has words for, as the web console's tolerant reading would.
  try {
    return _describeEvent(l, e, device: device);
  } on TypeError {
    final who = e['actor'] is String ? e['actor']! as String : l.evSomeone;
    return EventLine(PsIcons.circleDashed, l.evOther(who, '${e['kind'] ?? ''}'));
  }
}

EventLine _describeEvent(
  AppLocalizations l,
  Map<String, Object?> e, {
  String? device,
}) {
  final who = (e['actor'] as String?) ?? l.evSomeone;
  final d = (e['detail'] as Map?)?.cast<String, Object?>() ?? const {};
  final pc =
      (e['device'] as String?) ??
      device ??
      (d['host'] as String?) ??
      l.evAComputer;
  String s(String key, [String fallback = '']) {
    final v = d[key];
    return v == null ? fallback : '$v';
  }

  bool has(String key) {
    final v = d[key];
    return v != null && v != false && v != '' && v != 0;
  }

  final kind = e['kind'] as String? ?? '';
  switch (kind) {
    case 'connect':
      final from = d['from'] as String? ?? who;
      return EventLine(
        PsIcons.plugsConnected,
        d['relay'] == true ? l.evConnectRelay(from, pc) : l.evConnect(from, pc),
      );
    case 'connect_failed':
      return EventLine(
        PsIcons.linkBreak,
        l.evConnectFailed(d['from'] as String? ?? who, pc, s('reason')),
        warn: true,
      );
    case 'session_start':
      return EventLine(PsIcons.plugsConnected, l.evSessionStart(pc, s('viewer')));
    // Together: several people on one computer.
    case 'session_joined':
      return EventLine(PsIcons.users, l.evSessionJoined(s('viewer'), pc));
    case 'control_asked':
      return EventLine(PsIcons.hand, l.evControlAsked(s('viewer'), pc));
    case 'control_given':
      return EventLine(PsIcons.cursor, l.evControlGiven(s('by'), pc, s('viewer')));
    case 'control_taken':
      return EventLine(PsIcons.cursor, l.evControlTaken(s('viewer'), pc));
    case 'control_released':
      return EventLine(PsIcons.eye, l.evControlReleased(s('viewer'), pc));
    case 'viewer_removed':
      return EventLine(PsIcons.userMinus, l.evViewerRemoved(s('by'), s('viewer'), pc));
    // Get Help on a computer: another helper, and handing over.
    case 'helper_invited':
      return EventLine(PsIcons.userPlus, l.evHelperInvited(who, pc));
    case 'helper_invite_used':
      return EventLine(PsIcons.users, l.evHelperInviteUsed(s('viewer'), pc));
    case 'handed_over':
      return EventLine(PsIcons.cursor, l.evHandedOver(s('by'), pc, s('viewer')));
    case 'session_end':
      return EventLine(
        PsIcons.plugs,
        l.evSessionEnd(
          s('viewer'),
          pc,
          _duration(l, (d['seconds'] as num?)?.toInt() ?? 0),
        ),
      );
    case 'alert_sent':
      return EventLine(
        PsIcons.bellRinging,
        switch (d['event']) {
          'offline' => l.evAlertOffline(pc),
          'backups_failing' => l.evAlertBackups,
          'backups_ok' => l.evAlertBackupsOk,
          'disk_low' => l.evAlertDisk,
          'disk_ok' => l.evAlertDiskOk,
          _ => l.evAlertOnline(pc),
        },
        warn: const <Object?>{
          'offline',
          'backups_failing',
          'disk_low',
        }.contains(d['event']),
      );
    case 'alert_settings_changed':
      return EventLine(PsIcons.bellRinging, l.evAlertSettings(who));
    case 'alert_test_sent':
      return EventLine(PsIcons.megaphone, l.evAlertTest(who));
    case 'change_undone':
      return EventLine(
        PsIcons.arrowUUpLeft,
        d['kind'] == 'device_changed'
            ? l.evUndidDevice(who, pc)
            : l.evUndid(who),
      );
    case 'session_ended':
      return EventLine(PsIcons.phoneDisconnect, l.evSessionEnded(who, s('viewer'), pc));
    case 'sign_in':
      final extra = StringBuffer();
      if (has('sso')) extra.write(l.evSignInWith(s('sso')));
      if (d['app'] == true) extra.write(l.evSignInApp);
      if (d['recovery_code'] == true) extra.write(l.evSignInRecovery);
      if (d['how'] == 'new') extra.write(l.evSignInNew);
      if (d['how'] == 'email') extra.write(l.evSignInEmail);
      return EventLine(
        PsIcons.signIn,
        l.evSignIn(who, extra.toString()),
        warn: d['recovery_code'] == true,
      );
    case 'sign_in_failed':
      return EventLine(
        PsIcons.sealWarning,
        has('sso')
            ? l.evSignInFailedSso(s('sso'), s('username'))
            : has('code')
            ? l.evWrongCode(s('username'))
            : l.evWrongPassword(s('username')),
        warn: true,
      );
    case 'two_step_on':
      return EventLine(PsIcons.shieldCheck, l.evTwoStepOn(who));
    case 'two_step_off':
      return EventLine(PsIcons.shieldCheck, l.evTwoStepOff(who), warn: true);
    case 'two_step_reset':
      if (d['on_server'] == true) {
        return EventLine(
          PsIcons.shieldCheck,
          l.evTwoStepResetOnServer(s('for')),
          warn: true,
        );
      }
      return EventLine(
        PsIcons.shieldCheck,
        l.evTwoStepReset(who, s('for')),
        warn: true,
      );
    case 'recovery_codes':
      return EventLine(PsIcons.lifebuoy, l.evRecoveryCodes(who));
    case 'sign_out':
      return EventLine(PsIcons.signOut, l.evSignOut(who));
    case 'device_signed_out':
      return EventLine(
        PsIcons.signOut,
        has('address')
            ? l.evDeviceSignedOutAt(who, signedInName(l, d), s('address'))
            : l.evDeviceSignedOut(who, signedInName(l, d)),
      );
    case 'devices_signed_out':
      return EventLine(
        PsIcons.signOut,
        l.evDevicesSignedOut(who, (d['count'] as num?)?.toInt() ?? 0),
      );
    case 'password_set':
      return EventLine(PsIcons.password, l.evPasswordSet(who));
    case 'password_changed':
      return EventLine(PsIcons.password, l.evPasswordChanged(who));
    case 'password_reset':
      return EventLine(PsIcons.lockOpen, l.evPasswordReset(who));
    case 'reset_link_made':
      if (d['on_server'] == true) {
        return EventLine(
          PsIcons.lockOpen,
          l.evResetLinkOnServer(s('person')),
          warn: true,
        );
      }
      return EventLine(PsIcons.lockOpen, l.evResetLinkMade(who, s('person')));
    case 'device_left':
      return EventLine(PsIcons.minusCircle, l.evDeviceLeft(pc));
    case 'device_added':
      return EventLine(
        PsIcons.monitorArrowUp,
        l.evDeviceAdded(
          pc,
          who,
          '${has('group') ? l.evInGroup(s('group')) : ''}'
          '${has('key') ? l.evWithKey(s('key')) : ''}',
        ),
      );
    case 'deploy_key_made':
      return EventLine(
        PsIcons.barcode,
        l.evDeployKeyMade(
          who,
          s('name'),
          has('group') ? l.evForGroup(s('group')) : '',
        ),
      );
    case 'deploy_key_revoked':
      return EventLine(
        PsIcons.toggleLeft,
        l.evDeployKeyRevoked(who, s('name')),
      );
    case 'remote_desktop_opened':
      return EventLine(
        PsIcons.screencast,
        l.evRemoteDesktopOpened(who, s('host')),
      );
    case 'terminal_opened':
      return EventLine(
        PsIcons.terminal,
        l.evTerminalOpened(who, s('host'), s('as'), s('address')),
      );
    case 'files_opened':
      return EventLine(
        PsIcons.folderOpen,
        l.evFilesOpened(who, s('host'), s('as'), s('address')),
      );
    case 'web_terminal_on':
      return EventLine(PsIcons.terminal, l.evWebTerminalOn(who));
    case 'web_terminal_off':
      return EventLine(PsIcons.terminal, l.evWebTerminalOff(who));
    case 'input_blocked':
      return EventLine(PsIcons.handPalm, l.evInputBlocked(s('viewer'), pc));
    case 'input_unblocked':
      return EventLine(
        PsIcons.handPalm,
        switch (d['how']) {
          'computer' => l.evInputTakenBack(pc),
          'left' => l.evInputUnblockedLeft(s('viewer'), pc),
          'ended' => l.evInputUnblockedEnded(pc),
          _ => l.evInputUnblocked(s('viewer'), pc),
        },
      );
    case 'block_input_on':
      return EventLine(PsIcons.handPalm, l.evBlockInputOn(who));
    case 'block_input_off':
      return EventLine(PsIcons.handPalm, l.evBlockInputOff(who));
    case 'privacy_started':
      return EventLine(
        PsIcons.detective,
        l.evPrivacyStarted(s('viewer'), pc),
      );
    case 'privacy_ended':
      return EventLine(
        PsIcons.detective,
        switch (d['how']) {
          'computer' => l.evPrivacyEndedThere(pc),
          'left' => l.evPrivacyEndedLeft(s('viewer'), pc),
          'dropped' => l.evPrivacyEndedDropped(s('viewer'), pc),
          'ended' => l.evPrivacyEndedStopped(pc),
          _ => l.evPrivacyEnded(s('viewer'), pc),
        },
      );
    // A port forward started or stopped by whoever was connected (the
    // agent's forward.rs).
    case 'forward_started':
      return EventLine(
        PsIcons.arrowsLeftRight,
        // Started to a name: the addresses it had at the computer too.
        s('addrs').isEmpty
            ? l.evForwardStarted(s('viewer'), s('local'), s('target'), pc)
            : l.evForwardStartedAt(s('viewer'), s('local'), s('target'), s('addrs'), pc),
      );
    case 'forward_stopped':
      return EventLine(
        PsIcons.arrowsLeftRight,
        l.evForwardStopped(s('viewer'), s('local'), s('target'), pc),
      );
    // Recordings kept on the server (the server's recordings.rs).
    case 'recording_on':
      return EventLine(PsIcons.videoCamera, l.evRecordingOn(who));
    case 'recording_off':
      return EventLine(PsIcons.videoCameraSlash, l.evRecordingOff(who));
    case 'recordings_kept':
      return EventLine(PsIcons.videoCamera, l.evRecordingsKept(who, (d['days'] as num?)?.toInt() ?? 0, s('gb')));
    // Recordings that went: past how long they're kept, never all there,
    // or past the space they may take, from which computers.
    case 'recordings_pruned':
      final p = prunedArgs(d);
      return EventLine(PsIcons.trash, switch (p.key) {
        'evRecordingsPrunedAge' => l.evRecordingsPrunedAge(p.count, p.computers, p.days),
        'evRecordingsPrunedUnfinished' => l.evRecordingsPrunedUnfinished(p.count, p.computers),
        _ => l.evRecordingsPrunedSpace(p.count, p.computers, p.gb),
      });
    case 'recording_saved':
      final a = savedArgs(l, d);
      return switch (a.key) {
        'evRecordingNotKept' => EventLine(PsIcons.videoCameraSlash, l.evRecordingNotKept(pc, recordingWhy(l, d['cut'])), warn: true),
        'evRecordingSavedCut' => EventLine(PsIcons.videoCamera, l.evRecordingSavedCut(pc, a.length, a.size, a.people)),
        'evRecordingSavedCutNoPeople' => EventLine(PsIcons.videoCamera, l.evRecordingSavedCutNoPeople(pc, a.length, a.size)),
        'evRecordingSavedNoPeople' => EventLine(PsIcons.videoCamera, l.evRecordingSavedNoPeople(pc, a.length, a.size)),
        _ => EventLine(PsIcons.videoCamera, l.evRecordingSaved(pc, a.length, a.size, a.people)),
      };
    case 'recording_viewed':
      return EventLine(PsIcons.videoCamera, l.evRecordingViewed(who, pc));
    case 'recording_downloaded':
      return EventLine(PsIcons.downloadSimple, l.evRecordingDownloaded(who, pc));
    case 'recording_deleted':
      return EventLine(PsIcons.trash, l.evRecordingDeleted(who, pc, _duration(l, (d['seconds'] as num?)?.toInt() ?? 0)));
    case 'recording_missed':
      return EventLine(PsIcons.videoCameraSlash, l.evRecordingMissed(pc), warn: true);
    // A printout sent to whoever was in control (Remote Printing, the
    // agent's print.rs), with its pages when the agent counted them.
    case 'printed':
      final pages = d['pages'] is num ? (d['pages'] as num).toInt() : 0;
      return EventLine(
        PsIcons.printer,
        pages > 0
            ? l.evPrintedPages(s('viewer'), s('name'), pages, pc)
            : l.evPrinted(s('viewer'), s('name'), pc),
      );
    case 'privacy_mode_on':
      return EventLine(PsIcons.detective, l.evPrivacyModeOn(who));
    case 'privacy_mode_off':
      return EventLine(PsIcons.detective, l.evPrivacyModeOff(who));
    case 'pictures_on':
      return EventLine(PsIcons.image, l.evPicturesOn(who));
    case 'pictures_off':
      return EventLine(PsIcons.image, l.evPicturesOff(who));
    case 'file_downloaded':
      return EventLine(
        PsIcons.downloadSimple,
        l.evFileDownloaded(who, s('path'), pc),
      );
    case 'file_uploaded':
      return EventLine(
        PsIcons.uploadSimple,
        l.evFileUploaded(who, s('path'), pc),
      );
    case 'folder_made':
      return EventLine(PsIcons.folderPlus, l.evFolderMade(who, s('path'), pc));
    case 'file_renamed':
      return EventLine(
        PsIcons.pencilSimple,
        l.evFileRenamed(who, s('from'), s('to'), pc),
      );
    case 'file_deleted':
      return EventLine(
        PsIcons.trash,
        l.evFileDeleted(who, s('path'), pc),
        warn: true,
      );
    case 'share_link_made':
      return EventLine(PsIcons.link, l.evShareLinkMade(who, pc));
    case 'share_link_revoked':
      return EventLine(PsIcons.toggleLeft, l.evShareLinkOff(who, pc));
    case 'sync_deleted':
      return EventLine(PsIcons.trash, l.evSyncDeleted(who));
    case 'agent_updated':
      return EventLine(PsIcons.arrowCircleUp, l.evAgentUpdated(pc, s('build')));
    case 'agent_update_failed':
      return EventLine(
        PsIcons.arrowCircleUp,
        has('why') ? l.evUpdateFailed(pc, s('why')) : l.evUpdateFailedPlain(pc),
        warn: true,
      );
    case 'agent_update':
      return EventLine(PsIcons.arrowCircleUp, l.evAgentUpdate(who, pc));
    case 'restart_asked':
      return EventLine(PsIcons.repeat, l.evRestartAsked(who, pc));
    case 'upgrade_asked':
      return EventLine(PsIcons.shieldStar, l.evUpgradeAsked(who, pc));
    case 'upgrade_done':
      return EventLine(PsIcons.shieldStar, l.evUpgradeDone(pc));
    case 'upgrade_failed':
      return EventLine(
        PsIcons.shieldStar,
        has('why') ? l.evUpgradeFailed(pc, s('why')) : l.evUpgradeFailedPlain(pc),
        warn: true,
      );
    case 'display_support':
      return EventLine(
        PsIcons.rectangleDashed,
        d['action'] == 'update'
            ? l.evDisplaySupportUpdate(who, pc)
            : l.evDisplaySupport(who, pc),
      );
    case 'display_support_done':
      return EventLine(
        PsIcons.rectangleDashed,
        has('note')
            ? '${l.evDisplaySupportDone(pc)}. ${s('note')}'
            : l.evDisplaySupportDone(pc),
      );
    case 'display_support_failed':
      return EventLine(
        PsIcons.rectangleDashed,
        has('why') ? l.evDisplaySupportFailed(pc, s('why')) : l.evDisplaySupportFailedPlain(pc),
        warn: true,
      );
    case 'controller_support':
      return EventLine(
        PsIcons.gameController,
        d['action'] == 'update'
            ? l.evControllerSupportUpdate(who, pc)
            : l.evControllerSupport(who, pc),
      );
    case 'controller_support_done':
      return EventLine(
        PsIcons.gameController,
        has('note')
            ? '${l.evControllerSupportDone(pc)}. ${s('note')}'
            : l.evControllerSupportDone(pc),
      );
    case 'controller_support_failed':
      return EventLine(
        PsIcons.gameController,
        has('why') ? l.evControllerSupportFailed(pc, s('why')) : l.evControllerSupportFailedPlain(pc),
        warn: true,
      );
    case 'device_rejoined':
      return EventLine(PsIcons.monitorArrowUp, l.evRejoined(pc, who));
    case 'device_kept':
      return EventLine(PsIcons.monitorArrowUp, l.evDeviceKept(pc, who));
    case 'device_removed':
      return EventLine(
        PsIcons.minusCircle,
        l.evRemoved(who, pc, has('uninstall') ? l.evUninstalling : ''),
      );
    case 'device_changed':
      final what = <String>[
        if (has('name')) l.evChgName(s('name')),
        if (has('group')) l.evChgGroup(s('group')),
        if (has('access')) d['access'] == 'ask' ? l.evChgAsk : l.evChgNow,
        if (has('notes')) l.evChgNotes,
        if (d['tags'] is List)
          (d['tags'] as List).isEmpty
              ? l.evChgNoTags
              : l.evChgTags((d['tags'] as List).join(', ')),
      ];
      return EventLine(
        PsIcons.pencilSimple,
        l.evChanged(who, pc, what.isEmpty ? l.evChgNone : what.join(', ')),
      );
    case 'sso_provider_added':
      return EventLine(PsIcons.sealCheck, l.evSsoAdded(who, s('sso')));
    case 'sso_provider_changed':
      return EventLine(PsIcons.sealCheck, l.evSsoChanged(who, s('sso')));
    case 'sso_provider_removed':
      return EventLine(PsIcons.sealCheck, l.evSsoRemoved(who, s('sso')));
    case 'sso_linked':
      return EventLine(PsIcons.sealCheck, l.evSsoLinked(who, s('sso')));
    case 'sso_unlinked':
      return EventLine(PsIcons.sealCheck, l.evSsoUnlinked(who));
    case 'password_login_off':
      return EventLine(PsIcons.asterisk, l.evPasswordLoginOff(who));
    case 'password_login_on':
      if (d['on_server'] == true) {
        return EventLine(
          PsIcons.asterisk,
          l.evPasswordLoginOnServer,
          warn: true,
        );
      }
      return EventLine(PsIcons.asterisk, l.evPasswordLoginOn(who));
    case 'email_settings_changed':
      return EventLine(PsIcons.envelopeSimple, l.evEmailChanged(who));
    case 'email_test_sent':
      return EventLine(PsIcons.megaphone, l.evEmailTest(who));
    case 'reset_link_emailed':
      return EventLine(PsIcons.lockOpen, l.evResetEmailed(who));
    case 'email_changed':
      return EventLine(
        PsIcons.envelopeSimple,
        s('email').isEmpty
            ? l.evAddressRemoved(who)
            : l.evAddressChanged(who, s('email')),
      );
    case 'wake_sent':
      return EventLine(PsIcons.lightning, l.evWake(who, pc, _wakeExtra(l, d)));
    case 'host_wake_sent':
      return EventLine(
        PsIcons.lightning,
        l.evWake(who, s('host'), _wakeExtra(l, d)),
      );
    case 'host_power':
      return EventLine(PsIcons.plugCharging, switch (s('action')) {
        'sleep' => l.evPowerSleep(who, s('host')),
        'restart' => l.evPowerRestart(who, s('host')),
        _ => l.evPowerShutDown(who, s('host')),
      }, warn: true);
    case 'computer_power' when d['answered'] == false:
      // It went offline before answering: asked, not known to be done.
      return EventLine(PsIcons.plugCharging, switch (s('action')) {
        'sleep' => l.evPowerSleepAsked(who, pc),
        'restart' => l.evPowerRestartAsked(who, pc),
        'restart_safe' => l.evPowerRestartSafeAsked(who, pc),
        _ => l.evPowerShutDownAsked(who, pc),
      }, warn: true);
    case 'computer_power':
      return EventLine(PsIcons.plugCharging, switch (s('action')) {
        'sleep' => l.evPowerSleep(who, pc),
        'restart' => l.evPowerRestart(who, pc),
        'restart_safe' => l.evPowerRestartSafe(who, pc),
        _ => l.evPowerShutDown(who, pc),
      }, warn: true);
    case 'computer_power_failed':
      return EventLine(
        PsIcons.plugCharging,
        has('why') ? l.evPowerFailed(pc, s('why')) : l.evPowerFailedPlain(pc),
        warn: true,
      );
    case 'command_run':
      // What it was (its first line) and, once known, how it went. An exit
      // code that isn't a whole number is left out, as on the web.
      final exit = commandExit(d['exit']);
      final outcome = switch (d['outcome']) {
        'done' => l.evCommandOutcomeDone,
        'failed' =>
          exit == null
              ? l.evCommandOutcomeFailedPlain
              : l.evCommandOutcomeFailed(exit),
        'timed_out' => l.evCommandOutcomeTimedOut,
        'stopped' => l.evCommandOutcomeStopped,
        'lost' => l.evCommandOutcomeLost,
        'offline' => l.evCommandOutcomeOffline,
        'not_allowed' => l.evCommandOutcomeNotAllowed,
        'no_user' => l.evCommandOutcomeNoUser,
        'update' => l.evCommandOutcomeUpdate,
        'error' => l.evCommandOutcomeError,
        _ => '',
      };
      return EventLine(
        PsIcons.codeBlock,
        l.evCommandRun(who, pc, s('command')) + outcome,
        // Stopped is someone's choice, not a warning (as the results list).
        warn: const <String>{
          'failed',
          'timed_out',
          'lost',
          'error',
        }.contains(d['outcome']),
      );
    case 'run_command_on':
      return EventLine(PsIcons.codeBlock, l.evRunCommandOn(who));
    case 'run_command_off':
      return EventLine(PsIcons.codeBlock, l.evRunCommandOff(who));
    case 'lock_on_disconnect':
      return EventLine(
        PsIcons.lockKey,
        d['on'] == true
            ? l.evLockOnDisconnectOn(who, pc)
            : l.evLockOnDisconnectOff(who, pc),
      );
    case 'note_left':
      return EventLine(PsIcons.notePencil, l.evNoteLeft(who, pc));
    case 'note_read':
      return EventLine(PsIcons.notePencil, l.evNoteRead(pc));
    case 'computer_locked':
      final viewer = s('viewer');
      final text = has('error')
          ? l.evComputerLockFailed(pc, viewer, s('error'))
          : switch (d['how']) {
              'dropped' => l.evComputerLockedDropped(pc, viewer),
              'ended' => l.evComputerLockedEnded(pc, viewer),
              _ => l.evComputerLocked(pc, viewer),
            };
      return EventLine(
        PsIcons.lockKey,
        d['dry_run'] == true ? '$text${l.evDryRun}' : text,
        warn: has('error'),
      );
    case 'connection_notices':
      return EventLine(
        PsIcons.bell,
        d['on'] == true
            ? l.evConnectionNoticesOn(who, pc)
            : l.evConnectionNoticesOff(who, pc),
      );
    case 'diagnostics_on':
      return EventLine(
        PsIcons.chartLine,
        d['keep'] == true ? l.evDiagKeep(who, pc) : l.evDiagOn(who, pc),
      );
    case 'diagnostics_off':
      return EventLine(PsIcons.chartLine, l.evDiagOff(who, pc));
    case 'logs_fetched':
      return EventLine(PsIcons.scroll, l.evLogs(who, pc));
    case 'device_shared':
      // Lists, as the web's Array.isArray: anything else is none.
      final with_ = d['with'] is List
          ? (d['with']! as List).cast<Object?>()
          : const <Object?>[];
      final limited = d['limited'] is List
          ? (d['limited']! as List).cast<Object?>()
          : const <Object?>[];
      return EventLine(
        PsIcons.shareNetwork,
        with_.isEmpty
            ? l.evUnshared(who, pc)
            : l.evShared(
                who,
                pc,
                with_.join(', '),
                limited.isEmpty ? '' : l.evSharedLimited(limited.join(', ')),
              ),
      );
    case 'install_link_made':
      return EventLine(
        PsIcons.monitorArrowUp,
        l.evInstallLink(who, has('group') ? l.evForGroup(s('group')) : ''),
      );
    case 'password_policy':
      return EventLine(
        PsIcons.listChecks,
        l.evPolicy(
          who,
          d['policy'] == 'strong' ? l.evPolicyStrong : l.evPolicyStandard,
        ),
      );
    case 'backup_made':
      return EventLine(
        PsIcons.archive,
        d['scheduled'] == true ? l.evBackupScheduled : l.evBackupMade(who),
      );
    case 'backup_schedule':
      return EventLine(
        PsIcons.calendarDots,
        s('schedule') == 'off'
            ? l.evBackupOff(who)
            // Older entries have no zone: their time was UTC.
            : l.evBackupSchedule(who, s('schedule'), s('time'), d.containsKey('zone') ? s('zone') : 'UTC', s('retention')),
      );
    case 'backup_deleted':
      return EventLine(PsIcons.trash, l.evBackupDeleted(who), warn: true);
    case 'backup_token_made':
      return EventLine(
        PsIcons.archive,
        d['replaced'] == true ? l.evBackupTokenReplaced(who) : l.evBackupTokenMade(who),
        warn: true,
      );
    case 'backup_token_off':
      return EventLine(PsIcons.archive, l.evBackupTokenOff(who));
    case 'backup_downloaded':
      return EventLine(
        PsIcons.archive,
        d['locked'] == true
            ? l.evBackupDownloadedLocked(who, s('name'))
            : l.evBackupDownloaded(who, s('name')),
        warn: true,
      );
    case 'backup_pulled':
      return EventLine(PsIcons.archive, l.evBackupPulled);
    case 'backup_restored':
      return EventLine(
        PsIcons.boxArrowUp,
        l.evBackupRestored(who, s('name')),
        warn: true,
      );
    case 'server_renamed':
      return EventLine(
        PsIcons.pencilSimple,
        has('to') ? l.evServerNamed(who, s('to')) : l.evServerUnnamed(who),
      );
    case 'help_link_made':
      return EventLine(PsIcons.headset, l.evHelpLink(who));
    case 'help_link_canceled':
      return EventLine(PsIcons.headset, l.evHelpLinkCanceled(who));
    case 'help_started':
      return EventLine(
        PsIcons.headset,
        l.evHelpStarted(
          pc,
          who,
          has('system') ? l.evHelpSystem(s('system')) : '',
        ),
      );
    case 'help_ended':
      return EventLine(
        PsIcons.phoneDisconnect,
        l.evHelpEnded(pc, _duration(l, (d['seconds'] as num?)?.toInt() ?? 0)),
      );
    case 'setup':
      return EventLine(PsIcons.hardDrives, l.evSetup(who));
    case 'invite_made':
      return EventLine(PsIcons.userPlus, l.evInviteMade(who, _role(l, d['role'])));
    case 'invite_canceled':
      return EventLine(PsIcons.userMinus, l.evInviteCanceled(who));
    case 'person_joined':
      return EventLine(
        PsIcons.userPlus,
        has('sso')
            ? l.evJoinedSso(who, _role(l, d['role']), s('sso'))
            : l.evJoined(who, _role(l, d['role'])),
      );
    case 'person_removed':
      final moved = (d['moved'] as num?)?.toInt() ?? 0;
      return EventLine(
        PsIcons.minusCircle,
        l.evPersonRemoved(
          who,
          s('person'),
          moved == 0
              ? ''
              : moved == 1
              ? l.evMovedOne(who)
              : l.evMovedMany(moved, who),
        ),
      );
    case 'role_changed':
      // By a sign-in provider's claim: nobody here chose it.
      if (has('sso')) {
        return EventLine(
          PsIcons.userGear,
          l.evRoleBySso(s('person'), _role(l, d['role']), s('sso')),
          warn: true,
        );
      }
      return EventLine(
        PsIcons.userGear,
        l.evRoleChanged(who, s('person'), _role(l, d['role'])),
      );
    case 'renamed':
      return EventLine(PsIcons.pencilSimple, l.evRenamed(who, s('to')));
    default:
      return EventLine(PsIcons.circleDashed, l.evOther(who, kind));
  }
}

/// What a change was, as "was -> now" lines, for entries that kept what they
/// changed from: the same labels and words as the web console's diffLines
/// (by the same keys), never the raw detail keys.
List<String> diffLines(AppLocalizations l, Map<String, Object?> e) {
  final d = (e['detail'] as Map?)?.cast<String, Object?>() ?? const {};
  final from = d['from'];
  String show(Object? v) => v is List
      ? (v.isEmpty ? l.activityDiffNone : v.join(', '))
      : (v == null || v == '' ? l.activityDiffNone : '$v');
  final kind = e['kind'];
  // A command longer than its first line: the whole of it, under it.
  if (kind == 'command_run' &&
      d['text'] is String &&
      (d['text']! as String).trim() != '${d['command'] ?? ''}') {
    return <String>[(d['text']! as String).trim()];
  }
  if (kind == 'device_changed' && from is Map) {
    final labels = <String, String>{
      'name': l.deviceName,
      'group': l.deviceGroup,
      'access': l.deviceConnecting,
      'tags': l.deviceTags,
      'watch': l.deviceWatch,
    };
    String word(String k, Object? v) => switch (k) {
      'access' => v == 'ask' ? l.deviceAccessAsk : l.deviceAccessNow,
      'watch' => v == true ? l.peopleOn : l.peopleOff,
      _ => show(v),
    };
    return <String>[
      for (final k in from.keys.cast<String>())
        l.activityDiffLine(labels[k] ?? k, word(k, from[k]), word(k, d[k])),
    ];
  }
  if (kind == 'role_changed' && from is String) {
    String role(Object? v) =>
        v == 'admin' ? l.peopleRoleAdmin : l.peopleRoleMember;
    return <String>[
      l.activityDiffLine(l.peopleRole, role(from), role(d['role'])),
    ];
  }
  if (kind == 'server_renamed' && from != null) {
    return <String>[
      l.activityDiffLine(l.deviceName, show(from), show(d['to'])),
    ];
  }
  if (kind == 'password_policy' && from != null) {
    String policy(Object? p) =>
        p == 'strong' ? l.evPolicyStrong : l.evPolicyStandard;
    return <String>[
      l.activityDiffLine(l.adminPolicy, policy(from), policy(d['policy'])),
    ];
  }
  return const <String>[];
}

/// How a wake went out, from its Activity detail: through a router (and
/// whether it worked), through agent computers, from the server, or not at
/// all. Older entries said only `relayed` and `direct`.
String _wakeExtra(AppLocalizations l, Map<String, Object?> d) {
  final via = d['via'];
  if (via is String && via.isNotEmpty) {
    final result = d['result'];
    return result is Map && result['error'] != null
        ? l.evWakeThroughFailed(via)
        : l.evWakeThrough(via);
  }
  final asked = d['asked'];
  final relayed = d['relayed'];
  if ((asked is List && asked.isNotEmpty) ||
      relayed == true ||
      (relayed is num && relayed > 0)) {
    return l.evWakeRelayed;
  }
  if (d['direct'] == true) return l.evWakeDirect;
  if (d['unicast'] is String && d['network'] is String) return l.evWakeAcross;
  if (d['unicast'] is String) return l.evWakeUnicast;
  return asked is List ? l.evWakeNotSent : '';
}

/// A command's exit code from its Activity entry: a whole number, or null
/// for anything else (events.js's commandExit).
int? commandExit(Object? v) => switch (v) {
  final int n => n,
  final num n when n == n.roundToDouble() && n.isFinite => n.toInt(),
  final String t => int.tryParse(t.trim()),
  _ => null,
};
