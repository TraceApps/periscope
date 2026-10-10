import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';

/// What an activity entry says, its icon, and whether it's a warning.
class EventLine {
  const EventLine(this.icon, this.text, {this.warn = false});
  final IconData icon;
  final String text;
  final bool warn;
}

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
        Icons.devices_rounded,
        d['relay'] == true ? l.evConnectRelay(from, pc) : l.evConnect(from, pc),
      );
    case 'connect_failed':
      return EventLine(
        Icons.devices_rounded,
        l.evConnectFailed(d['from'] as String? ?? who, pc, s('reason')),
        warn: true,
      );
    case 'session_start':
      return EventLine(
        Icons.layers_outlined,
        l.evSessionStart(pc, s('viewer')),
      );
    case 'session_end':
      return EventLine(
        Icons.layers_outlined,
        l.evSessionEnd(
          pc,
          s('viewer'),
          _duration(l, (d['seconds'] as num?)?.toInt() ?? 0),
        ),
      );
    case 'alert_sent':
      return EventLine(
        Icons.notifications_active_outlined,
        d['event'] == 'offline' ? l.evAlertOffline(pc) : l.evAlertOnline(pc),
        warn: d['event'] == 'offline',
      );
    case 'alert_settings_changed':
      return EventLine(Icons.settings_outlined, l.evAlertSettings(who));
    case 'alert_test_sent':
      return EventLine(Icons.settings_outlined, l.evAlertTest(who));
    case 'change_undone':
      return EventLine(
        Icons.undo_rounded,
        d['kind'] == 'device_changed'
            ? l.evUndidDevice(who, pc)
            : l.evUndid(who),
      );
    case 'session_ended':
      return EventLine(
        Icons.layers_outlined,
        l.evSessionEnded(who, s('viewer'), pc),
      );
    case 'sign_in':
      final extra = StringBuffer();
      if (has('sso')) extra.write(l.evSignInWith(s('sso')));
      if (d['app'] == true) extra.write(l.evSignInApp);
      if (d['recovery_code'] == true) extra.write(l.evSignInRecovery);
      if (d['how'] == 'new') extra.write(l.evSignInNew);
      if (d['how'] == 'email') extra.write(l.evSignInEmail);
      return EventLine(
        Icons.person_outline_rounded,
        l.evSignIn(who, extra.toString()),
        warn: d['recovery_code'] == true,
      );
    case 'sign_in_failed':
      return EventLine(
        Icons.key_rounded,
        has('sso')
            ? l.evSignInFailedSso(s('sso'), s('username'))
            : has('code')
            ? l.evWrongCode(s('username'))
            : l.evWrongPassword(s('username')),
        warn: true,
      );
    case 'two_step_on':
      return EventLine(Icons.key_rounded, l.evTwoStepOn(who));
    case 'two_step_off':
      return EventLine(Icons.key_rounded, l.evTwoStepOff(who), warn: true);
    case 'two_step_reset':
      return EventLine(
        Icons.key_rounded,
        l.evTwoStepReset(who, s('for')),
        warn: true,
      );
    case 'recovery_codes':
      return EventLine(Icons.key_rounded, l.evRecoveryCodes(who));
    case 'sign_out':
      return EventLine(Icons.logout_rounded, l.evSignOut(who));
    case 'password_changed':
      return EventLine(Icons.key_rounded, l.evPasswordChanged(who));
    case 'password_reset':
      return EventLine(Icons.key_rounded, l.evPasswordReset(who));
    case 'reset_link_made':
      return EventLine(Icons.key_rounded, l.evResetLinkMade(who, s('person')));
    case 'device_left':
      return EventLine(Icons.devices_rounded, l.evDeviceLeft(pc));
    case 'device_added':
      return EventLine(
        Icons.add_rounded,
        l.evDeviceAdded(
          pc,
          who,
          '${has('group') ? l.evInGroup(s('group')) : ''}'
          '${has('key') ? l.evWithKey(s('key')) : ''}',
        ),
      );
    case 'deploy_key_made':
      return EventLine(
        Icons.upload_rounded,
        l.evDeployKeyMade(
          who,
          s('name'),
          has('group') ? l.evForGroup(s('group')) : '',
        ),
      );
    case 'deploy_key_revoked':
      return EventLine(
        Icons.upload_rounded,
        l.evDeployKeyRevoked(who, s('name')),
      );
    case 'remote_desktop_opened':
      return EventLine(
        Icons.desktop_windows_rounded,
        l.evRemoteDesktopOpened(who, s('host')),
      );
    case 'terminal_opened':
      return EventLine(
        Icons.terminal_rounded,
        l.evTerminalOpened(who, s('host'), s('as'), s('address')),
      );
    case 'files_opened':
      return EventLine(
        Icons.folder_outlined,
        l.evFilesOpened(who, s('host'), s('as'), s('address')),
      );
    case 'web_terminal_on':
      return EventLine(Icons.terminal_rounded, l.evWebTerminalOn(who));
    case 'web_terminal_off':
      return EventLine(Icons.terminal_rounded, l.evWebTerminalOff(who));
    case 'pictures_on':
      return EventLine(Icons.settings_outlined, l.evPicturesOn(who));
    case 'pictures_off':
      return EventLine(Icons.settings_outlined, l.evPicturesOff(who));
    case 'file_downloaded':
      return EventLine(
        Icons.download_rounded,
        l.evFileDownloaded(who, s('path'), pc),
      );
    case 'file_uploaded':
      return EventLine(
        Icons.upload_file_rounded,
        l.evFileUploaded(who, s('path'), pc),
      );
    case 'folder_made':
      return EventLine(
        Icons.create_new_folder_outlined,
        l.evFolderMade(who, s('path'), pc),
      );
    case 'file_renamed':
      return EventLine(
        Icons.drive_file_rename_outline_rounded,
        l.evFileRenamed(who, s('from'), s('to'), pc),
      );
    case 'file_deleted':
      return EventLine(
        Icons.delete_outline_rounded,
        l.evFileDeleted(who, s('path'), pc),
        warn: true,
      );
    case 'share_link_made':
      return EventLine(Icons.link_rounded, l.evShareLinkMade(who, pc));
    case 'share_link_revoked':
      return EventLine(Icons.link_off_rounded, l.evShareLinkOff(who, pc));
    case 'sync_deleted':
      return EventLine(Icons.cloud_off_outlined, l.evSyncDeleted(who));
    case 'agent_updated':
      return EventLine(Icons.upload_rounded, l.evAgentUpdated(pc, s('build')));
    case 'agent_update_failed':
      return EventLine(
        Icons.upload_rounded,
        l.evUpdateFailed(pc, s('why')),
        warn: true,
      );
    case 'agent_update':
      return EventLine(Icons.upload_rounded, l.evAgentUpdate(who, pc));
    case 'upgrade_asked':
      return EventLine(Icons.upload_rounded, l.evUpgradeAsked(who, pc));
    case 'upgrade_done':
      return EventLine(Icons.upload_rounded, l.evUpgradeDone(pc));
    case 'upgrade_failed':
      return EventLine(
        Icons.upload_rounded,
        l.evUpgradeFailed(pc, s('why')),
        warn: true,
      );
    case 'display_support':
      return EventLine(
        Icons.fit_screen_outlined,
        d['action'] == 'update'
            ? l.evDisplaySupportUpdate(who, pc)
            : l.evDisplaySupport(who, pc),
      );
    case 'display_support_done':
      return EventLine(
        Icons.fit_screen_outlined,
        has('note')
            ? '${l.evDisplaySupportDone(pc)}. ${s('note')}'
            : l.evDisplaySupportDone(pc),
      );
    case 'display_support_failed':
      return EventLine(
        Icons.fit_screen_outlined,
        l.evDisplaySupportFailed(pc, s('why')),
        warn: true,
      );
    case 'controller_support':
      return EventLine(
        Icons.sports_esports_outlined,
        d['action'] == 'update'
            ? l.evControllerSupportUpdate(who, pc)
            : l.evControllerSupport(who, pc),
      );
    case 'controller_support_done':
      return EventLine(
        Icons.sports_esports_outlined,
        has('note')
            ? '${l.evControllerSupportDone(pc)}. ${s('note')}'
            : l.evControllerSupportDone(pc),
      );
    case 'controller_support_failed':
      return EventLine(
        Icons.sports_esports_outlined,
        l.evControllerSupportFailed(pc, s('why')),
        warn: true,
      );
    case 'device_rejoined':
      return EventLine(Icons.add_rounded, l.evRejoined(pc, who));
    case 'device_removed':
      return EventLine(
        Icons.delete_outline_rounded,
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
        Icons.settings_outlined,
        l.evChanged(who, pc, what.isEmpty ? l.evChgNone : what.join(', ')),
      );
    case 'sso_provider_added':
      return EventLine(Icons.key_rounded, l.evSsoAdded(who, s('sso')));
    case 'sso_provider_changed':
      return EventLine(Icons.key_rounded, l.evSsoChanged(who, s('sso')));
    case 'sso_provider_removed':
      return EventLine(Icons.key_rounded, l.evSsoRemoved(who, s('sso')));
    case 'sso_linked':
      return EventLine(Icons.key_rounded, l.evSsoLinked(who, s('sso')));
    case 'sso_unlinked':
      return EventLine(Icons.key_rounded, l.evSsoUnlinked(who));
    case 'password_login_off':
      return EventLine(Icons.gpp_bad_outlined, l.evPasswordLoginOff(who));
    case 'password_login_on':
      return EventLine(Icons.key_rounded, l.evPasswordLoginOn(who));
    case 'email_settings_changed':
      return EventLine(Icons.settings_outlined, l.evEmailChanged(who));
    case 'email_test_sent':
      return EventLine(Icons.settings_outlined, l.evEmailTest(who));
    case 'reset_link_emailed':
      return EventLine(Icons.key_rounded, l.evResetEmailed(who));
    case 'wake_sent':
      return EventLine(Icons.bolt_rounded, l.evWake(who, pc, _wakeExtra(l, d)));
    case 'host_wake_sent':
      return EventLine(
        Icons.bolt_rounded,
        l.evWake(who, s('host'), _wakeExtra(l, d)),
      );
    case 'host_power':
      return EventLine(Icons.power_settings_new_rounded, switch (s('action')) {
        'sleep' => l.evPowerSleep(who, s('host')),
        'restart' => l.evPowerRestart(who, s('host')),
        _ => l.evPowerShutDown(who, s('host')),
      }, warn: true);
    case 'connection_notices':
      return EventLine(
        Icons.notifications_outlined,
        d['on'] == true
            ? l.evConnectionNoticesOn(who, pc)
            : l.evConnectionNoticesOff(who, pc),
      );
    case 'diagnostics_on':
      return EventLine(
        Icons.show_chart_rounded,
        d['keep'] == true ? l.evDiagKeep(who, pc) : l.evDiagOn(who, pc),
      );
    case 'diagnostics_off':
      return EventLine(Icons.show_chart_rounded, l.evDiagOff(who, pc));
    case 'logs_fetched':
      return EventLine(Icons.download_rounded, l.evLogs(who, pc));
    case 'device_shared':
      final with_ = (d['with'] as List?)?.cast<Object?>() ?? const <Object?>[];
      final limited =
          (d['limited'] as List?)?.cast<Object?>() ?? const <Object?>[];
      return EventLine(
        Icons.share_outlined,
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
        Icons.add_rounded,
        l.evInstallLink(who, has('group') ? l.evForGroup(s('group')) : ''),
      );
    case 'password_policy':
      return EventLine(
        Icons.key_rounded,
        l.evPolicy(
          who,
          d['policy'] == 'strong' ? l.evPolicyStrong : l.evPolicyStandard,
        ),
      );
    case 'backup_made':
      return EventLine(
        Icons.settings_outlined,
        d['scheduled'] == true ? l.evBackupScheduled : l.evBackupMade(who),
      );
    case 'backup_schedule':
      return EventLine(
        Icons.settings_outlined,
        s('schedule') == 'off'
            ? l.evBackupOff(who)
            : l.evBackupSchedule(who, s('schedule'), s('time'), s('retention')),
      );
    case 'backup_deleted':
      return EventLine(
        Icons.settings_outlined,
        l.evBackupDeleted(who),
        warn: true,
      );
    case 'backup_restored':
      return EventLine(
        Icons.settings_outlined,
        l.evBackupRestored(who, s('name')),
        warn: true,
      );
    case 'server_renamed':
      return EventLine(
        Icons.settings_outlined,
        has('to') ? l.evServerNamed(who, s('to')) : l.evServerUnnamed(who),
      );
    case 'help_link_made':
      return EventLine(Icons.people_outline_rounded, l.evHelpLink(who));
    case 'help_started':
      return EventLine(
        Icons.people_outline_rounded,
        l.evHelpStarted(
          pc,
          who,
          has('system') ? l.evHelpSystem(s('system')) : '',
        ),
      );
    case 'help_ended':
      return EventLine(
        Icons.people_outline_rounded,
        l.evHelpEnded(pc, _duration(l, (d['seconds'] as num?)?.toInt() ?? 0)),
      );
    case 'setup':
      return EventLine(Icons.settings_outlined, l.evSetup(who));
    case 'invite_made':
      return EventLine(
        Icons.people_outline_rounded,
        l.evInviteMade(who, _role(l, d['role'])),
      );
    case 'invite_canceled':
      return EventLine(Icons.people_outline_rounded, l.evInviteCanceled(who));
    case 'person_joined':
      return EventLine(
        Icons.people_outline_rounded,
        l.evJoined(who, _role(l, d['role'])),
      );
    case 'person_removed':
      final moved = (d['moved'] as num?)?.toInt() ?? 0;
      return EventLine(
        Icons.delete_outline_rounded,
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
      return EventLine(
        Icons.people_outline_rounded,
        l.evRoleChanged(who, s('person'), _role(l, d['role'])),
      );
    case 'renamed':
      return EventLine(Icons.person_outline_rounded, l.evRenamed(who, s('to')));
    default:
      return EventLine(Icons.show_chart_rounded, l.evOther(who, kind));
  }
}

/// What a change was, as "was -> now" lines, for entries that kept what they
/// changed from.
List<String> diffLines(Map<String, Object?> e) {
  final d = (e['detail'] as Map?)?.cast<String, Object?>() ?? const {};
  final from = d['from'];
  String show(Object? v) => v is List
      ? (v.isEmpty ? '-' : v.join(', '))
      : (v == null || v == '' ? '-' : '$v');
  final kind = e['kind'];
  if (kind == 'device_changed' && from is Map) {
    return <String>[
      for (final k in from.keys) '$k: ${show(from[k])} \u2192 ${show(d[k])}',
    ];
  }
  if (kind == 'role_changed' && from is String) {
    return <String>['role: $from \u2192 ${d['role']}'];
  }
  if (kind == 'server_renamed' && from != null) {
    return <String>['name: ${show(from)} \u2192 ${show(d['to'])}'];
  }
  if (kind == 'password_policy' && from != null) {
    return <String>['policy: $from \u2192 ${d['policy']}'];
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
