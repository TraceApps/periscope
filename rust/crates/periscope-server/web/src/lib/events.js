// What each activity entry says, for the Activity page and a computer's
// page alike.

export const duration = (s) => {
  if (s < 60) return `${s} s`;
  if (s < 3600) return `${Math.round(s / 60)} min`;
  const h = Math.floor(s / 3600);
  const m = Math.round((s % 3600) / 60);
  return m ? `${h} h ${m} min` : `${h} h`;
};
const role = (r) => (r === 'admin' ? 'an admin' : 'a member');

/** What an entry says, its icon, and whether it's a warning. */
export function describe(e) {
  const who = e.actor ?? 'Someone';
  const d = e.detail ?? {};
  const pc = e.device ?? d.host ?? 'a computer';
  switch (e.kind) {
    case 'connect':
      return { icon: 'plugs-connected', text: `${d.from ?? who} connected to ${pc}${d.relay ? ', through the server' : ''}` };
    case 'connect_failed':
      return { icon: 'link-break', warn: true, text: `${d.from ?? who} couldn't connect to ${pc}: ${d.reason}` };
    case 'session_start':
      return { icon: 'plugs-connected', text: `${pc} in use by ${d.viewer}` };
    case 'session_end':
      return { icon: 'plugs', text: `${d.viewer} stopped using ${pc}, after ${duration(d.seconds ?? 0)}` };
    case 'alert_sent':
      return { icon: 'bell-ringing', warn: d.event === 'offline', text: d.event === 'offline' ? `An alert went out: ${pc} has been offline a while` : `An alert went out: ${pc} is back online` };
    case 'alert_settings_changed':
      return { icon: 'bell-ringing', text: `${who} changed the alert settings` };
    case 'alert_test_sent':
      return { icon: 'megaphone', text: `${who} sent a test alert` };
    case 'change_undone':
      return { icon: 'arrow-u-up-left', text: `${who} undid a change${d.kind === 'device_changed' ? ` to ${pc}` : ''}` };
    case 'session_ended':
      return { icon: 'phone-disconnect', text: `${who} ended the session of ${d.viewer ?? 'someone'} on ${pc}` };
    case 'sign_in':
      return {
        icon: 'sign-in',
        warn: !!d.recovery_code,
        text: `${who} signed in${d.sso ? ` with ${d.sso}` : ''}${d.app ? ' from the app' : ''}${d.recovery_code ? ' with a recovery code' : ''}${d.how === 'new' ? ', a new person' : d.how === 'email' ? ', found by email' : ''}`,
      };
    case 'sign_in_failed':
      return {
        icon: 'seal-warning',
        warn: true,
        text: d.sso
          ? `${d.sso} sign-in for “${d.username}” wasn't let in: nobody here is linked to it`
          : d.code ? `Wrong two-step code for “${d.username}”` : `Wrong password for “${d.username}”`,
      };
    case 'two_step_on':
      return { icon: 'shield-check', text: `${who} turned on two-step verification` };
    case 'two_step_off':
      return { icon: 'shield-check', warn: true, text: `${who} turned off two-step verification` };
    case 'two_step_reset':
      return { icon: 'shield-check', warn: true, text: `${who} turned off two-step verification for ${d.for}` };
    case 'recovery_codes':
      return { icon: 'lifebuoy', text: `${who} made new recovery codes` };
    case 'sign_out':
      return { icon: 'sign-out', text: `${who} signed out` };
    case 'password_changed':
      return { icon: 'password', text: `${who} changed their password` };
    case 'password_reset':
      return { icon: 'lock-open', text: `${who} set a new password with a reset link` };
    case 'reset_link_made':
      return { icon: 'lock-open', text: `${who} made a password reset link for ${d.person}` };
    case 'device_left':
      return { icon: 'minus-circle', text: `${pc} uninstalled Periscope Agent, and left` };
    case 'device_added':
      return {
        icon: 'monitor-arrow-up',
        text: `${pc} joined, for ${who}${d.group ? `, in ${d.group}` : ''}${d.key ? `, with the deploy key “${d.key}”` : ''}`,
      };
    case 'deploy_key_made':
      return { icon: 'barcode', text: `${who} made the deploy key “${d.name}”${d.group ? ` for ${d.group}` : ''}` };
    case 'deploy_key_revoked':
      return { icon: 'toggle-left', text: `${who} turned off the deploy key “${d.name}”` };
    case 'agent_update':
      return { icon: 'arrow-circle-up', text: `${who} told ${pc} to update its agent` };
    case 'agent_updated':
      return { icon: 'arrow-circle-up', text: `${pc} updated its agent${d.build ? ` (build ${d.build})` : ''}` };
    case 'restart_asked':
      return { icon: 'repeat', text: `${who} asked ${pc} to restart` };
    case 'upgrade_asked':
      return { icon: 'shield-star', text: `${who} asked ${pc} to upgrade to full access` };
    case 'upgrade_done':
      return { icon: 'shield-star', text: `${pc} upgraded to full access: its agent runs as the service now` };
    case 'upgrade_failed':
      return { icon: 'shield-star', warn: true, text: `Upgrading ${pc} to full access failed${d.why ? `: ${d.why}` : ''}` };
    case 'display_support':
      return { icon: 'rectangle-dashed', text: `${who} asked ${pc} to ${d.action === 'update' ? 'update' : 'install'} its virtual display` };
    case 'display_support_done':
      return { icon: 'rectangle-dashed', text: `${pc} installed its virtual display${d.note ? `. ${d.note}` : ''}` };
    case 'display_support_failed':
      return { icon: 'rectangle-dashed', warn: true, text: `Installing the virtual display on ${pc} failed${d.why ? `: ${d.why}` : ''}` };
    case 'controller_support':
      return { icon: 'game-controller', text: `${who} asked ${pc} to ${d.action === 'update' ? 'update' : 'install'} controller support` };
    case 'controller_support_done':
      return { icon: 'game-controller', text: `${pc} installed controller support${d.note ? `. ${d.note}` : ''}` };
    case 'controller_support_failed':
      return { icon: 'game-controller', warn: true, text: `Installing controller support on ${pc} failed${d.why ? `: ${d.why}` : ''}` };
    case 'agent_update_failed':
      return { icon: 'arrow-circle-up', warn: true, text: `The update of ${pc} failed${d.why ? `: ${d.why}` : ''}` };
    case 'device_rejoined':
      return { icon: 'monitor-arrow-up', text: `${pc} joined again, for ${who}` };
    case 'device_removed':
      return { icon: 'minus-circle', text: `${who} removed ${pc}${d.uninstall ? ', uninstalling its agent' : ''}` };
    case 'device_changed': {
      const what = [
        d.name && `named it “${d.name}”`,
        d.group && `put it in ${d.group}`,
        d.access && (d.access === 'ask' ? 'set it to ask every time' : 'set it to connect right away'),
        d.notes && 'changed its notes',
        Array.isArray(d.tags) && (d.tags.length ? `tagged it ${d.tags.join(', ')}` : 'took off its tags'),
      ].filter(Boolean);
      return { icon: 'pencil-simple', text: `${who} changed ${pc}: ${what.join(', ') || 'no change'}` };
    }
    case 'sso_provider_added':
      return { icon: 'seal-check', text: `${who} added ${d.sso} as a way to sign in` };
    case 'sso_provider_changed':
      return { icon: 'seal-check', text: `${who} changed the ${d.sso} sign-in` };
    case 'sso_provider_removed':
      return { icon: 'seal-check', text: `${who} removed the ${d.sso} sign-in` };
    case 'sso_linked':
      return { icon: 'seal-check', text: `${who} added ${d.sso} to their sign-ins` };
    case 'sso_unlinked':
      return { icon: 'seal-check', text: `${who} took a provider off their sign-ins` };
    case 'password_login_off':
      return { icon: 'asterisk', text: `${who} turned off password sign-in` };
    case 'password_login_on':
      return { icon: 'asterisk', text: `${who} turned password sign-in back on` };
    case 'email_settings_changed':
      return { icon: 'envelope-simple', text: `${who} changed the email settings` };
    case 'email_test_sent':
      return { icon: 'megaphone', text: `${who} sent a test email` };
    case 'reset_link_emailed':
      return { icon: 'lock-open', text: `${who} asked for a password reset link by email` };
    case 'wake_sent':
      return { icon: 'lightning', text: `${who} woke ${pc}${wakeExtra(d)}` };
    case 'host_wake_sent':
      return { icon: 'lightning', text: `${who} woke ${d.host}${wakeExtra(d)}` };
    case 'host_power':
      return { icon: 'plug-charging', text: `${who} ${{ sleep: 'put', restart: 'restarted', shutdown: 'shut down' }[d.action] ?? 'powered'} ${d.host}${d.action === 'sleep' ? ' to sleep' : ''}`, warn: true };
    case 'connection_notices':
      return { icon: 'bell', text: `${who} turned ${d.on ? 'on' : 'off'} connection notices on ${pc}` };
    case 'diagnostics_on':
      return { icon: 'chart-line', text: `${who} turned on detailed logging on ${pc}, ${d.keep ? 'until turned off' : 'for an hour'}` };
    case 'diagnostics_off':
      return { icon: 'chart-line', text: `${who} turned off detailed logging on ${pc}` };
    case 'logs_fetched':
      return { icon: 'scroll', text: `${who} fetched the log of ${pc}` };
    case 'device_shared':
      return {
        icon: 'share-network',
        text: d.with?.length
          ? `${who} shared ${pc} with ${d.with.join(', ')}${d.limited?.length ? ` (${d.limited.join(', ')} with limits)` : ''}`
          : `${who} stopped sharing ${pc}`,
      };
    case 'install_link_made':
      return { icon: 'monitor-arrow-up', text: `${who} made an install link${d.group ? ` for ${d.group}` : ''}` };
    case 'password_policy':
      return { icon: 'list-checks', text: `${who} set the password policy to ${d.policy === 'strong' ? 'Strong' : 'Standard'}` };
    case 'remote_desktop_opened':
      return { icon: 'screencast', text: `${who} opened the remote desktop ${d.host}` };
    case 'terminal_opened':
      return { icon: 'terminal', text: `${who} opened a terminal to ${d.host} (${d.as}@${d.address})` };
    case 'files_opened':
      return { icon: 'folder-open', text: `${who} opened the files on ${d.host} (${d.as}@${d.address})` };
    case 'web_terminal_on':
      return { icon: 'terminal', text: `${who} turned on the web terminal` };
    case 'web_terminal_off':
      return { icon: 'terminal', text: `${who} turned off the web terminal` };
    case 'file_downloaded':
      return { icon: 'download-simple', text: `${who} downloaded ${d.path} from ${pc}` };
    case 'file_uploaded':
      return { icon: 'upload-simple', text: `${who} sent a file to ${d.path} on ${pc}` };
    case 'folder_made':
      return { icon: 'folder-plus', text: `${who} made the folder ${d.path} on ${pc}` };
    case 'file_renamed':
      return { icon: 'pencil-simple', text: `${who} renamed ${d.from} to ${d.to} on ${pc}` };
    case 'file_deleted':
      return { icon: 'trash', text: `${who} deleted ${d.path} on ${pc}`, warn: true };
    case 'share_link_made':
      return { icon: 'link', text: `${who} made a link to watch ${pc} (${d.minutes} min${d.uses ? `, ${d.uses} opens` : ''}${d.ask ? '' : ', no asking'})` };
    case 'share_link_revoked':
      return { icon: 'toggle-left', text: `${who} turned off a link to ${pc}` };
    case 'sync_deleted':
      return { icon: 'trash', text: `${who} deleted their synced connections` };
    case 'pictures_on':
      return { icon: 'image', text: `${who} turned on computer pictures` };
    case 'pictures_off':
      return { icon: 'image', text: `${who} turned off computer pictures and deleted them` };
    case 'backup_made':
      return { icon: 'archive', text: d.scheduled ? 'The server made a scheduled backup' : `${who} made a backup` };
    case 'backup_schedule':
      return { icon: 'calendar-dots', text: d.schedule === 'off' ? `${who} turned off scheduled backups` : `${who} set backups to ${d.schedule} at ${d.time} UTC, keeping ${d.retention}` };
    case 'backup_deleted':
      return { icon: 'trash', text: `${who} deleted a backup`, warn: true };
    case 'backup_restored':
      return { icon: 'box-arrow-up', text: `${who} restored the server from a backup (${d.name})`, warn: true };
    case 'server_renamed':
      return { icon: 'pencil-simple', text: d.to ? `${who} named this server “${d.to}”` : `${who} took this server's name off` };
    case 'help_link_made':
      return { icon: 'headset', text: `${who} made a help link` };
    case 'help_started':
      return { icon: 'headset', text: `${pc} is ready for ${who} to help${d.system ? ` (${d.system})` : ''}` };
    case 'help_ended':
      return { icon: 'phone-disconnect', text: `The help session with ${pc} ended, after ${duration(d.seconds ?? 0)}` };
    case 'setup':
      return { icon: 'hard-drives', text: `${who} set up this server` };
    case 'invite_made':
      return { icon: 'user-plus', text: `${who} made an invite for ${role(d.role)}` };
    case 'invite_canceled':
      return { icon: 'user-minus', text: `${who} canceled an invite` };
    case 'person_joined':
      return { icon: 'user-plus', text: `${who} joined, as ${role(d.role)}` };
    case 'person_removed':
      return {
        icon: 'minus-circle',
        text: `${who} removed ${d.person}${d.moved ? `; their ${d.moved === 1 ? 'computer is' : `${d.moved} computers are`} ${who}'s now` : ''}`,
      };
    case 'role_changed':
      return { icon: 'user-gear', text: `${who} made ${d.person} ${role(d.role)}` };
    case 'renamed':
      return { icon: 'pencil-simple', text: `${who} is ${d.to} now` };
    default:
      return { icon: 'circle-dashed', text: `${who}: ${e.kind}` };
  }
}

/** What a change was, as "was -> now" lines, for entries that kept what they
 *  changed from (see the server's activity undo). */
export function diffLines(e) {
  const d = e.detail ?? {};
  const f = d.from;
  const show = (v) => (Array.isArray(v) ? (v.length ? v.join(', ') : 'none') : v === '' || v == null ? 'none' : String(v));
  if (e.kind === 'device_changed' && f && typeof f === 'object') {
    const label = { name: 'Name', group: 'Group', access: 'Connecting', tags: 'Tags', watch: 'Offline Alerts' };
    const word = (k, v) => (k === 'access' ? (v === 'ask' ? 'Ask Every Time' : 'Connect Right Away') : k === 'watch' ? (v ? 'On' : 'Off') : show(v));
    return Object.keys(f).map((k) => `${label[k] ?? k}: ${word(k, f[k])} \u2192 ${word(k, d[k])}`);
  }
  if (e.kind === 'role_changed' && typeof f === 'string') return [`Role: ${f === 'admin' ? 'Admin' : 'Member'} \u2192 ${d.role === 'admin' ? 'Admin' : 'Member'}`];
  if (e.kind === 'server_renamed' && f !== undefined) return [`Name: ${show(f)} \u2192 ${show(d.to)}`];
  if (e.kind === 'password_policy' && f) {
    const name = (p) => (p === 'strong' ? 'Strong' : 'Standard');
    return [`Password Policy: ${name(f)} \u2192 ${name(d.policy)}`];
  }
  return [];
}

// How a wake went out, from its Activity detail: through a router (and whether
// it worked), through agent computers, from the server, or not at all. Older
// entries said only `relayed` and `direct`.
function wakeExtra(d) {
  if (d.via) return d.result?.error ? `, through ${d.via}, but it couldn't send it` : `, through ${d.via}`;
  if ((Array.isArray(d.asked) && d.asked.length) || d.relayed === true || d.relayed > 0) return ', through a computer on its network';
  if (d.direct) return ', from the server';
  if (d.unicast && d.network) return ', to its network and straight to its address';
  if (d.unicast) return ', straight to its address';
  return Array.isArray(d.asked) ? ', but nothing on its network could send it' : '';
}
