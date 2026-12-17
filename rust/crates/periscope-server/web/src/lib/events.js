// What each activity entry says, for the Activity page and a computer's
// page alike: the app's words, by the same keys (lib/features/server/
// manage/events.dart, describeEvent), so the two read the same.
import { t } from './i18n.js';
import { deviceName } from './signed-in.js';
import { bytes } from './health.js';
import { savedLine, prunedLine } from './recordings.js';

export const duration = (s) => {
  if (s < 60) return t('evSeconds', { n: s });
  if (s < 3600) return t('evMinutes', { n: Math.round(s / 60) });
  const h = Math.floor(s / 3600);
  const m = Math.round((s % 3600) / 60);
  return m ? t('evHoursMinutes', { h, m }) : t('evHours', { h });
};
const role = (r) => (r === 'admin' ? t('evRoleAdmin') : t('evRoleMember'));

/** What an entry says, its icon, and whether it's a warning. */
export function describe(e) {
  const who = e.actor ?? t('evSomeone');
  const d = e.detail ?? {};
  const pc = e.device ?? d.host ?? t('evAComputer');
  // A detail as text (empty when missing), and whether it says anything.
  const s = (k) => (d[k] == null ? '' : `${d[k]}`);
  const has = (k) => d[k] != null && d[k] !== false && d[k] !== '' && d[k] !== 0;
  const from = d.from ?? who;
  switch (e.kind) {
    case 'connect':
      return { icon: 'plugs-connected', text: d.relay === true ? t('evConnectRelay', { from, pc }) : t('evConnect', { from, pc }) };
    case 'connect_failed':
      return { icon: 'link-break', warn: true, text: t('evConnectFailed', { from, pc, reason: s('reason') }) };
    case 'session_start':
      return { icon: 'plugs-connected', text: t('evSessionStart', { pc, viewer: s('viewer') }) };
    // Together: several people on one computer.
    case 'session_joined':
      return { icon: 'users', text: t('evSessionJoined', { viewer: s('viewer'), pc }) };
    case 'control_asked':
      return { icon: 'hand', text: t('evControlAsked', { viewer: s('viewer'), pc }) };
    case 'control_given':
      return { icon: 'cursor', text: t('evControlGiven', { by: s('by'), pc, viewer: s('viewer') }) };
    case 'control_taken':
      return { icon: 'cursor', text: t('evControlTaken', { viewer: s('viewer'), pc }) };
    case 'control_released':
      return { icon: 'eye', text: t('evControlReleased', { viewer: s('viewer'), pc }) };
    case 'viewer_removed':
      return { icon: 'user-minus', text: t('evViewerRemoved', { by: s('by'), viewer: s('viewer'), pc }) };
    // Get Help on a computer: another helper, and handing over.
    case 'helper_invited':
      return { icon: 'user-plus', text: t('evHelperInvited', { who, pc }) };
    case 'helper_invite_used':
      return { icon: 'users', text: t('evHelperInviteUsed', { viewer: s('viewer'), pc }) };
    case 'handed_over':
      return { icon: 'cursor', text: t('evHandedOver', { by: s('by'), pc, viewer: s('viewer') }) };
    case 'session_end':
      return { icon: 'plugs', text: t('evSessionEnd', { viewer: s('viewer'), pc, time: duration(d.seconds ?? 0) }) };
    case 'alert_sent': {
      const words = { offline: t('evAlertOffline', { pc }), backups_failing: t('evAlertBackups'), backups_ok: t('evAlertBackupsOk'), disk_low: t('evAlertDisk'), disk_ok: t('evAlertDiskOk') };
      return { icon: 'bell-ringing', warn: ['offline', 'backups_failing', 'disk_low'].includes(d.event), text: words[d.event] ?? t('evAlertOnline', { pc }) };
    }
    case 'alert_settings_changed':
      return { icon: 'bell-ringing', text: t('evAlertSettings', { who }) };
    case 'alert_test_sent':
      return { icon: 'megaphone', text: t('evAlertTest', { who }) };
    case 'change_undone':
      return { icon: 'arrow-u-up-left', text: d.kind === 'device_changed' ? t('evUndidDevice', { who, pc }) : t('evUndid', { who }) };
    case 'session_ended':
      return { icon: 'phone-disconnect', text: t('evSessionEnded', { who, viewer: s('viewer'), pc }) };
    case 'sign_in': {
      let extra = '';
      if (has('sso')) extra += t('evSignInWith', { sso: s('sso') });
      if (d.app === true) extra += t('evSignInApp');
      if (d.recovery_code === true) extra += t('evSignInRecovery');
      if (d.how === 'new') extra += t('evSignInNew');
      if (d.how === 'email') extra += t('evSignInEmail');
      return { icon: 'sign-in', warn: d.recovery_code === true, text: t('evSignIn', { who, extra }) };
    }
    case 'sign_in_failed':
      return {
        icon: 'seal-warning',
        warn: true,
        text: has('sso')
          ? t('evSignInFailedSso', { sso: s('sso'), username: s('username') })
          : has('code') ? t('evWrongCode', { username: s('username') }) : t('evWrongPassword', { username: s('username') }),
      };
    case 'two_step_on':
      return { icon: 'shield-check', text: t('evTwoStepOn', { who }) };
    case 'two_step_off':
      return { icon: 'shield-check', warn: true, text: t('evTwoStepOff', { who }) };
    case 'two_step_reset':
      if (d.on_server === true) return { icon: 'shield-check', warn: true, text: t('evTwoStepResetOnServer', { person: s('for') }) };
      return { icon: 'shield-check', warn: true, text: t('evTwoStepReset', { who, person: s('for') }) };
    case 'recovery_codes':
      return { icon: 'lifebuoy', text: t('evRecoveryCodes', { who }) };
    case 'sign_out':
      return { icon: 'sign-out', text: t('evSignOut', { who }) };
    case 'device_signed_out':
      return {
        icon: 'sign-out',
        text: has('address')
          ? t('evDeviceSignedOutAt', { who, device: deviceName(d), address: s('address') })
          : t('evDeviceSignedOut', { who, device: deviceName(d) }),
      };
    case 'devices_signed_out':
      return { icon: 'sign-out', text: t('evDevicesSignedOut', { who, count: d.count ?? 0 }) };
    case 'password_set':
      return { icon: 'password', text: t('evPasswordSet', { who }) };
    case 'password_changed':
      return { icon: 'password', text: t('evPasswordChanged', { who }) };
    case 'password_reset':
      return { icon: 'lock-open', text: t('evPasswordReset', { who }) };
    case 'reset_link_made':
      if (d.on_server === true) return { icon: 'lock-open', warn: true, text: t('evResetLinkOnServer', { person: s('person') }) };
      return { icon: 'lock-open', text: t('evResetLinkMade', { who, person: s('person') }) };
    case 'device_left':
      return { icon: 'minus-circle', text: t('evDeviceLeft', { pc }) };
    case 'device_added':
      return {
        icon: 'monitor-arrow-up',
        text: t('evDeviceAdded', {
          pc,
          who,
          extra: `${has('group') ? t('evInGroup', { group: s('group') }) : ''}${has('key') ? t('evWithKey', { key: s('key') }) : ''}`,
        }),
      };
    case 'deploy_key_made':
      return { icon: 'barcode', text: t('evDeployKeyMade', { who, name: s('name'), extra: has('group') ? t('evForGroup', { group: s('group') }) : '' }) };
    case 'deploy_key_revoked':
      return { icon: 'toggle-left', text: t('evDeployKeyRevoked', { who, name: s('name') }) };
    case 'agent_update':
      return { icon: 'arrow-circle-up', text: t('evAgentUpdate', { who, pc }) };
    case 'agent_updated':
      return { icon: 'arrow-circle-up', text: t('evAgentUpdated', { computer: pc, build: s('build') }) };
    case 'restart_asked':
      return { icon: 'repeat', text: t('evRestartAsked', { who, pc }) };
    case 'upgrade_asked':
      return { icon: 'shield-star', text: t('evUpgradeAsked', { who, pc }) };
    case 'upgrade_done':
      return { icon: 'shield-star', text: t('evUpgradeDone', { pc }) };
    case 'upgrade_failed':
      return { icon: 'shield-star', warn: true, text: (has('why') ? t('evUpgradeFailed', { pc, why: s('why') }) : t('evUpgradeFailedPlain', { pc })) };
    case 'display_support':
      return { icon: 'rectangle-dashed', text: d.action === 'update' ? t('evDisplaySupportUpdate', { who, pc }) : t('evDisplaySupport', { who, pc }) };
    case 'display_support_done':
      return { icon: 'rectangle-dashed', text: has('note') ? `${t('evDisplaySupportDone', { pc })}. ${s('note')}` : t('evDisplaySupportDone', { pc }) };
    case 'display_support_failed':
      return { icon: 'rectangle-dashed', warn: true, text: (has('why') ? t('evDisplaySupportFailed', { pc, why: s('why') }) : t('evDisplaySupportFailedPlain', { pc })) };
    case 'controller_support':
      return { icon: 'game-controller', text: d.action === 'update' ? t('evControllerSupportUpdate', { who, pc }) : t('evControllerSupport', { who, pc }) };
    case 'controller_support_done':
      return { icon: 'game-controller', text: has('note') ? `${t('evControllerSupportDone', { pc })}. ${s('note')}` : t('evControllerSupportDone', { pc }) };
    case 'controller_support_failed':
      return { icon: 'game-controller', warn: true, text: (has('why') ? t('evControllerSupportFailed', { pc, why: s('why') }) : t('evControllerSupportFailedPlain', { pc })) };
    case 'agent_update_failed':
      return { icon: 'arrow-circle-up', warn: true, text: (has('why') ? t('evUpdateFailed', { pc, why: s('why') }) : t('evUpdateFailedPlain', { pc })) };
    case 'device_rejoined':
      return { icon: 'monitor-arrow-up', text: t('evRejoined', { pc, who }) };
    case 'device_kept':
      return { icon: 'monitor-arrow-up', text: t('evDeviceKept', { pc, who }) };
    case 'device_removed':
      return { icon: 'minus-circle', text: t('evRemoved', { who, pc, extra: has('uninstall') ? t('evUninstalling') : '' }) };
    case 'device_changed': {
      const what = [
        has('name') && t('evChgName', { name: s('name') }),
        has('group') && t('evChgGroup', { group: s('group') }),
        has('access') && (d.access === 'ask' ? t('evChgAsk') : t('evChgNow')),
        has('notes') && t('evChgNotes'),
        Array.isArray(d.tags) && (d.tags.length ? t('evChgTags', { tags: d.tags.join(', ') }) : t('evChgNoTags')),
      ].filter(Boolean);
      return { icon: 'pencil-simple', text: t('evChanged', { who, pc, what: what.join(', ') || t('evChgNone') }) };
    }
    case 'sso_provider_added':
      return { icon: 'seal-check', text: t('evSsoAdded', { who, sso: s('sso') }) };
    case 'sso_provider_changed':
      return { icon: 'seal-check', text: t('evSsoChanged', { who, sso: s('sso') }) };
    case 'sso_provider_removed':
      return { icon: 'seal-check', text: t('evSsoRemoved', { who, sso: s('sso') }) };
    case 'sso_linked':
      return { icon: 'seal-check', text: t('evSsoLinked', { who, sso: s('sso') }) };
    case 'sso_unlinked':
      return { icon: 'seal-check', text: t('evSsoUnlinked', { who }) };
    case 'password_login_off':
      return { icon: 'asterisk', text: t('evPasswordLoginOff', { who }) };
    case 'password_login_on':
      if (d.on_server === true) return { icon: 'asterisk', warn: true, text: t('evPasswordLoginOnServer') };
      return { icon: 'asterisk', text: t('evPasswordLoginOn', { who }) };
    case 'email_settings_changed':
      return { icon: 'envelope-simple', text: t('evEmailChanged', { who }) };
    case 'email_test_sent':
      return { icon: 'megaphone', text: t('evEmailTest', { who }) };
    case 'reset_link_emailed':
      return { icon: 'lock-open', text: t('evResetEmailed', { who }) };
    case 'email_changed':
      return { icon: 'envelope-simple', text: d.email ? t('evAddressChanged', { who, email: d.email }) : t('evAddressRemoved', { who }) };
    case 'wake_sent':
      return { icon: 'lightning', text: t('evWake', { who, pc, extra: wakeExtra(d) }) };
    case 'host_wake_sent':
      return { icon: 'lightning', text: t('evWake', { who, pc: s('host'), extra: wakeExtra(d) }) };
    case 'host_power': {
      const host = s('host');
      const text = d.action === 'sleep' ? t('evPowerSleep', { who, pc: host })
        : d.action === 'restart' ? t('evPowerRestart', { who, pc: host })
        : t('evPowerShutDown', { who, pc: host });
      return { icon: 'plug-charging', text, warn: true };
    }
    case 'computer_power': {
      // Gone offline before answering: asked, not known to be done.
      if (d.answered === false) {
        const asked = d.action === 'sleep' ? t('evPowerSleepAsked', { who, pc })
          : d.action === 'restart' ? t('evPowerRestartAsked', { who, pc })
          : d.action === 'restart_safe' ? t('evPowerRestartSafeAsked', { who, pc })
          : t('evPowerShutDownAsked', { who, pc });
        return { icon: 'plug-charging', text: asked, warn: true };
      }
      const text = d.action === 'sleep' ? t('evPowerSleep', { who, pc })
        : d.action === 'restart' ? t('evPowerRestart', { who, pc })
        : d.action === 'restart_safe' ? t('evPowerRestartSafe', { who, pc })
        : t('evPowerShutDown', { who, pc });
      return { icon: 'plug-charging', text, warn: true };
    }
    case 'computer_power_failed':
      return { icon: 'plug-charging', text: has('why') ? t('evPowerFailed', { pc, why: s('why') }) : t('evPowerFailedPlain', { pc }), warn: true };
    case 'command_run': {
      // What it was (its first line) and, once known, how it went. An exit
      // code that isn't a whole number is left out, as in the app.
      const exit = commandExit(d.exit);
      const outcome = d.outcome === 'done' ? t('evCommandOutcomeDone')
        : d.outcome === 'failed' ? (exit == null ? t('evCommandOutcomeFailedPlain') : t('evCommandOutcomeFailed', { code: exit }))
        : d.outcome === 'timed_out' ? t('evCommandOutcomeTimedOut')
        : d.outcome === 'stopped' ? t('evCommandOutcomeStopped')
        : d.outcome === 'lost' ? t('evCommandOutcomeLost')
        : d.outcome === 'offline' ? t('evCommandOutcomeOffline')
        : d.outcome === 'not_allowed' ? t('evCommandOutcomeNotAllowed')
        : d.outcome === 'no_user' ? t('evCommandOutcomeNoUser')
        : d.outcome === 'update' ? t('evCommandOutcomeUpdate')
        : d.outcome === 'error' ? t('evCommandOutcomeError')
        : '';
      // Stopped is someone's choice, not a warning (as the results list).
      const bad = ['failed', 'timed_out', 'lost', 'error'].includes(d.outcome);
      return { icon: 'code-block', text: t('evCommandRun', { who, pc, command: s('command') }) + outcome, warn: bad };
    }
    case 'run_command_on':
      return { icon: 'code-block', text: t('evRunCommandOn', { who }) };
    case 'run_command_off':
      return { icon: 'code-block', text: t('evRunCommandOff', { who }) };
    case 'lock_on_disconnect':
      return { icon: 'lock-key', text: d.on === true ? t('evLockOnDisconnectOn', { who, pc }) : t('evLockOnDisconnectOff', { who, pc }) };
    case 'note_left':
      return { icon: 'note-pencil', text: t('evNoteLeft', { who, pc }) };
    case 'note_read':
      return { icon: 'note-pencil', text: t('evNoteRead', { pc }) };
    case 'computer_locked': {
      const viewer = s('viewer');
      const text = d.error ? t('evComputerLockFailed', { pc, viewer, why: s('error') })
        : d.how === 'dropped' ? t('evComputerLockedDropped', { pc, viewer })
        : d.how === 'ended' ? t('evComputerLockedEnded', { pc, viewer })
        : t('evComputerLocked', { pc, viewer });
      return { icon: 'lock-key', warn: !!d.error, text: d.dry_run === true ? text + t('evDryRun') : text };
    }
    case 'connection_notices':
      return { icon: 'bell', text: d.on === true ? t('evConnectionNoticesOn', { who, pc }) : t('evConnectionNoticesOff', { who, pc }) };
    case 'diagnostics_on':
      return { icon: 'chart-line', text: d.keep === true ? t('evDiagKeep', { who, pc }) : t('evDiagOn', { who, pc }) };
    case 'diagnostics_off':
      return { icon: 'chart-line', text: t('evDiagOff', { who, pc }) };
    case 'logs_fetched':
      return { icon: 'scroll', text: t('evLogs', { who, pc }) };
    case 'device_shared': {
      const withList = Array.isArray(d.with) ? d.with : [];
      const limited = Array.isArray(d.limited) ? d.limited : [];
      return {
        icon: 'share-network',
        text: withList.length
          ? t('evShared', { who, pc, people: withList.join(', '), extra: limited.length ? t('evSharedLimited', { people: limited.join(', ') }) : '' })
          : t('evUnshared', { who, pc }),
      };
    }
    case 'install_link_made':
      return { icon: 'monitor-arrow-up', text: t('evInstallLink', { who, extra: has('group') ? t('evForGroup', { group: s('group') }) : '' }) };
    case 'password_policy':
      return { icon: 'list-checks', text: t('evPolicy', { who, policy: d.policy === 'strong' ? t('evPolicyStrong') : t('evPolicyStandard') }) };
    case 'remote_desktop_opened':
      return { icon: 'screencast', text: t('evRemoteDesktopOpened', { who, host: s('host') }) };
    case 'terminal_opened':
      return { icon: 'terminal', text: t('evTerminalOpened', { who, host: s('host'), as: s('as'), address: s('address') }) };
    case 'files_opened':
      return { icon: 'folder-open', text: t('evFilesOpened', { who, host: s('host'), as: s('as'), address: s('address') }) };
    case 'web_terminal_on':
      return { icon: 'terminal', text: t('evWebTerminalOn', { who }) };
    case 'web_terminal_off':
      return { icon: 'terminal', text: t('evWebTerminalOff', { who }) };
    case 'input_blocked':
      return { icon: 'hand-palm', text: t('evInputBlocked', { viewer: s('viewer'), pc }) };
    case 'input_unblocked':
      return {
        icon: 'hand-palm',
        text: d.how === 'computer' ? t('evInputTakenBack', { pc })
          : d.how === 'left' ? t('evInputUnblockedLeft', { viewer: s('viewer'), pc })
          : d.how === 'ended' ? t('evInputUnblockedEnded', { pc })
          : t('evInputUnblocked', { viewer: s('viewer'), pc }),
      };
    case 'privacy_started':
      return { icon: 'detective', text: t('evPrivacyStarted', { viewer: s('viewer'), pc }) };
    case 'privacy_ended':
      return {
        icon: 'detective',
        text: d.how === 'computer' ? t('evPrivacyEndedThere', { pc })
          : d.how === 'left' ? t('evPrivacyEndedLeft', { viewer: s('viewer'), pc })
          : d.how === 'dropped' ? t('evPrivacyEndedDropped', { viewer: s('viewer'), pc })
          : d.how === 'ended' ? t('evPrivacyEndedStopped', { pc })
          : t('evPrivacyEnded', { viewer: s('viewer'), pc }),
      };
    // A port forward started or stopped by whoever was connected (the
    // agent's forward.rs).
    case 'forward_started':
      // Started to a name: the addresses it had at the computer too.
      return { icon: 'arrows-left-right', text: s('addrs')
        ? t('evForwardStartedAt', { viewer: s('viewer'), local: s('local'), target: s('target'), addresses: s('addrs'), pc })
        : t('evForwardStarted', { viewer: s('viewer'), local: s('local'), target: s('target'), pc }) };
    case 'forward_stopped':
      return { icon: 'arrows-left-right', text: t('evForwardStopped', { viewer: s('viewer'), local: s('local'), target: s('target'), pc }) };
    // Record Sessions (the server's recordings.rs): turned on or off, how
    // long they're kept, and each recording kept, played, saved, deleted
    // or missed (an older agent).
    case 'recording_on':
      return { icon: 'video-camera', text: t('evRecordingOn', { who }) };
    case 'recording_off':
      return { icon: 'video-camera-slash', text: t('evRecordingOff', { who }) };
    case 'recordings_kept':
      return { icon: 'video-camera', text: t('evRecordingsKept', { who, days: d.days ?? 0, gb: String(d.gb ?? '') }) };
    // Recordings that went: past how long they're kept, never all there,
    // or past the space they may take, from which computers.
    case 'recordings_pruned':
      return { icon: 'trash', text: prunedLine(d) };
    case 'recording_saved': {
      const kept = !!d.size;
      return { icon: kept ? 'video-camera' : 'video-camera-slash', warn: !kept,
        text: savedLine(d, pc, { length: duration(d.seconds ?? 0), size: bytes(d.size ?? 0) }) };
    }
    case 'recording_viewed':
      return { icon: 'video-camera', text: t('evRecordingViewed', { who, pc }) };
    case 'recording_downloaded':
      return { icon: 'download-simple', text: t('evRecordingDownloaded', { who, pc }) };
    case 'recording_deleted':
      return { icon: 'trash', text: t('evRecordingDeleted', { who, pc, length: duration(d.seconds ?? 0) }) };
    case 'recording_missed':
      return { icon: 'video-camera-slash', warn: true, text: t('evRecordingMissed', { pc }) };
    // A printout sent to whoever was in control (Remote Printing, the
    // agent's print.rs), with its pages when the agent counted them.
    case 'printed':
      return { icon: 'printer', text: Number(d.pages) > 0
        ? t('evPrintedPages', { viewer: s('viewer'), name: s('name'), count: Number(d.pages), pc })
        : t('evPrinted', { viewer: s('viewer'), name: s('name'), pc }) };
    case 'privacy_mode_on':
      return { icon: 'detective', text: t('evPrivacyModeOn', { who }) };
    case 'privacy_mode_off':
      return { icon: 'detective', text: t('evPrivacyModeOff', { who }) };
    case 'block_input_on':
      return { icon: 'hand-palm', text: t('evBlockInputOn', { who }) };
    case 'block_input_off':
      return { icon: 'hand-palm', text: t('evBlockInputOff', { who }) };
    case 'file_downloaded':
      return { icon: 'download-simple', text: t('evFileDownloaded', { who, path: s('path'), pc }) };
    case 'file_uploaded':
      return { icon: 'upload-simple', text: t('evFileUploaded', { who, path: s('path'), pc }) };
    case 'folder_made':
      return { icon: 'folder-plus', text: t('evFolderMade', { who, path: s('path'), pc }) };
    case 'file_renamed':
      return { icon: 'pencil-simple', text: t('evFileRenamed', { who, from: s('from'), to: s('to'), pc }) };
    case 'file_deleted':
      return { icon: 'trash', text: t('evFileDeleted', { who, path: s('path'), pc }), warn: true };
    case 'share_link_made':
      return { icon: 'link', text: t('evShareLinkMade', { who, pc }) };
    case 'share_link_revoked':
      return { icon: 'toggle-left', text: t('evShareLinkOff', { who, pc }) };
    case 'sync_deleted':
      return { icon: 'trash', text: t('evSyncDeleted', { who }) };
    case 'pictures_on':
      return { icon: 'image', text: t('evPicturesOn', { who }) };
    case 'pictures_off':
      return { icon: 'image', text: t('evPicturesOff', { who }) };
    case 'backup_made':
      return { icon: 'archive', text: d.scheduled === true ? t('evBackupScheduled') : t('evBackupMade', { who }) };
    case 'backup_schedule':
      return {
        icon: 'calendar-dots',
        text: s('schedule') === 'off'
          ? t('evBackupOff', { who })
          // Older entries have no zone: their time was UTC.
          : t('evBackupSchedule', { who, schedule: s('schedule'), time: s('time'), zone: has('zone') ? s('zone') : 'UTC', keep: s('retention') }),
      };
    case 'backup_deleted':
      return { icon: 'trash', text: t('evBackupDeleted', { who }), warn: true };
    case 'backup_restored':
      return { icon: 'box-arrow-up', text: t('evBackupRestored', { who, name: s('name') }), warn: true };
    case 'backup_token_made':
      return { icon: 'archive', text: d.replaced === true ? t('evBackupTokenReplaced', { who }) : t('evBackupTokenMade', { who }), warn: true };
    case 'backup_token_off':
      return { icon: 'archive', text: t('evBackupTokenOff', { who }) };
    case 'backup_downloaded':
      return { icon: 'archive', warn: true, text: d.locked === true ? t('evBackupDownloadedLocked', { who, name: s('name') }) : t('evBackupDownloaded', { who, name: s('name') }) };
    case 'backup_pulled':
      return { icon: 'archive', text: t('evBackupPulled') };
    case 'server_renamed':
      return { icon: 'pencil-simple', text: has('to') ? t('evServerNamed', { who, name: s('to') }) : t('evServerUnnamed', { who }) };
    case 'help_link_made':
      return { icon: 'headset', text: t('evHelpLink', { who }) };
    case 'help_link_canceled':
      return { icon: 'headset', text: t('evHelpLinkCanceled', { who }) };
    case 'help_started':
      return { icon: 'headset', text: t('evHelpStarted', { pc, who, extra: has('system') ? t('evHelpSystem', { system: s('system') }) : '' }) };
    case 'help_ended':
      return { icon: 'phone-disconnect', text: t('evHelpEnded', { pc, time: duration(d.seconds ?? 0) }) };
    case 'setup':
      return { icon: 'hard-drives', text: t('evSetup', { who }) };
    case 'invite_made':
      return { icon: 'user-plus', text: t('evInviteMade', { who, role: role(d.role) }) };
    case 'invite_canceled':
      return { icon: 'user-minus', text: t('evInviteCanceled', { who }) };
    case 'person_joined':
      return { icon: 'user-plus', text: has('sso') ? t('evJoinedSso', { who, role: role(d.role), sso: s('sso') }) : t('evJoined', { who, role: role(d.role) }) };
    case 'person_removed': {
      const moved = Number(d.moved ?? 0) || 0;
      return {
        icon: 'minus-circle',
        text: t('evPersonRemoved', {
          who,
          person: s('person'),
          extra: moved === 0 ? '' : moved === 1 ? t('evMovedOne', { who }) : t('evMovedMany', { count: moved, who }),
        }),
      };
    }
    case 'role_changed':
      // By a sign-in provider's claim: nobody here chose it.
      if (has('sso')) return { icon: 'user-gear', warn: true, text: t('evRoleBySso', { person: s('person'), role: role(d.role), sso: s('sso') }) };
      return { icon: 'user-gear', text: t('evRoleChanged', { who, person: s('person'), role: role(d.role) }) };
    case 'renamed':
      return { icon: 'pencil-simple', text: t('evRenamed', { who, name: s('to') }) };
    default:
      return { icon: 'circle-dashed', text: t('evOther', { who, kind: e.kind }) };
  }
}

/** What a change was, as "was -> now" lines, for entries that kept what they
 *  changed from (see the server's activity undo). The same labels and words
 *  as the app's diffLines. */
export function diffLines(e) {
  const d = e.detail ?? {};
  const f = d.from;
  const none = t('activityDiffNone');
  const show = (v) => (Array.isArray(v) ? (v.length ? v.join(', ') : none) : v === '' || v == null ? none : String(v));
  const line = (label, was, now) => t('activityDiffLine', { label, was, now });
  // A command longer than its first line: the whole of it, under it.
  if (e.kind === 'command_run' && typeof d.text === 'string' && d.text.trim() !== `${d.command ?? ''}`) return [d.text.trim()];
  if (e.kind === 'device_changed' && f && typeof f === 'object') {
    const label = { name: t('deviceName'), group: t('deviceGroup'), access: t('deviceConnecting'), tags: t('deviceTags'), watch: t('deviceWatch') };
    const word = (k, v) => (k === 'access' ? (v === 'ask' ? t('deviceAccessAsk') : t('deviceAccessNow')) : k === 'watch' ? (v === true ? t('peopleOn') : t('peopleOff')) : show(v));
    return Object.keys(f).map((k) => line(label[k] ?? k, word(k, f[k]), word(k, d[k])));
  }
  const roleName = (r) => (r === 'admin' ? t('peopleRoleAdmin') : t('peopleRoleMember'));
  if (e.kind === 'role_changed' && typeof f === 'string') return [line(t('peopleRole'), roleName(f), roleName(d.role))];
  if (e.kind === 'server_renamed' && f != null) return [line(t('deviceName'), show(f), show(d.to))];
  if (e.kind === 'password_policy' && f != null) {
    const name = (p) => (p === 'strong' ? t('evPolicyStrong') : t('evPolicyStandard'));
    return [line(t('adminPolicy'), name(f), name(d.policy))];
  }
  return [];
}

// How a wake went out, from its Activity detail: through a router (and whether
// it worked), through agent computers, from the server, or not at all. Older
// entries said only `relayed` and `direct`.
function wakeExtra(d) {
  if (typeof d.via === 'string' && d.via) return d.result?.error != null ? t('evWakeThroughFailed', { via: d.via }) : t('evWakeThrough', { via: d.via });
  if ((Array.isArray(d.asked) && d.asked.length) || d.relayed === true || d.relayed > 0) return t('evWakeRelayed');
  if (d.direct === true) return t('evWakeDirect');
  if (typeof d.unicast === 'string' && typeof d.network === 'string') return t('evWakeAcross');
  if (typeof d.unicast === 'string') return t('evWakeUnicast');
  return Array.isArray(d.asked) ? t('evWakeNotSent') : '';
}

// A command's exit code from its Activity entry: a whole number, or null
// for anything else (events.dart's commandExit).
export function commandExit(v) {
  if (typeof v === 'number') return Number.isInteger(v) ? v : null;
  if (typeof v === 'string' && /^\s*[+-]?\d+\s*$/.test(v)) return Number.parseInt(v, 10);
  return null;
}
