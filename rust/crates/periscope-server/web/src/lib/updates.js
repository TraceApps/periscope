import { t } from './i18n.js';

/** What an agent's update has got to, in words, from `device.update`
 *  ({ state, percent, detail }) as the agent said it. */
export function updateStatus(u) {
  if (!u) return null;
  switch (u.state) {
    case 'sent':
      return u.silent
        ? { text: t('updSentSilent') }
        : { text: t('updSent') };
    case 'downloading':
      return { text: u.percent == null ? t('updDownloadingNow') : t('updDownloading', { percent: u.percent }), percent: u.percent };
    case 'verifying':
      return { text: t('updVerifying') };
    case 'waiting':
      return { text: t('updWaiting') };
    case 'installing':
      return { text: t('updInstalling') };
    case 'failed':
      return { text: t('updFailed'), failed: true, detail: u.detail || '' };
    default:
      return null;
  }
}

/** Whether an agent update is under way: the agent saying how it's going
 *  (and it hasn't failed), or, before it says anything, asked for here a
 *  moment ago ([updating]). */
export function updateRunning(d, updating = false) {
  return d?.update ? d.update.state !== 'failed' : !!updating;
}

/** What a computer's card says while its agent is behind the server's
 *  ({ text, tip, action }), or null when it isn't: an admin's Update (or
 *  Update Failed: Try Again), the update's progress, else Out of Date with
 *  who can update it. [updating]: Update was pressed here a moment ago.
 *  The app's agentBadge (lib/features/server/manage/agent_update.dart)
 *  says the same; tests/updates.test.mjs and test/agent_update_test.dart. */
export function agentBadge(d, { admin = false, updating = false } = {}) {
  if (d?.agent !== 'behind') return null;
  const u = updateStatus(d.update);
  // Try Again is an admin's (the server refuses anyone else's); others read
  // the failure.
  if (u?.failed && admin) return { text: t('computersUpdateFailedRetry'), tip: t('computersUpdateRetryTip', { detail: u.detail }).trim(), action: 'retry' };
  if (u) return { text: u.text, tip: null, action: null };
  if (updating) return { text: d.viewer ? t('computersUpdatingAfterSession') : t('computersUpdating'), tip: null, action: null };
  if (admin && d.online) {
    return { text: t('bulkUpdate'), tip: d.agent_version ? t('computersUpdateAgentFrom', { version: d.agent_version }) : t('computersUpdateAgentTip'), action: 'update' };
  }
  return { text: t('agentBehind'), tip: d.online ? t('computersAdminCanUpdate') : t('computersUpdateWhenOnline'), action: null };
}

/** Where installing the virtual display driver on [pc] has got to, in words. */
export function displaySupportStatus(c) {
  if (!c) return null;
  switch (c.state) {
    case 'sent':
      return { text: t('csSent'), running: true };
    case 'downloading':
      return { text: t('csDownloading'), running: true };
    case 'installing':
      return { text: t('csInstalling'), running: true };
    case 'done':
      return { text: t('vdDone'), detail: c.detail || '' };
    case 'failed':
      return { text: t('vdFailed'), failed: true, detail: c.detail || '' };
    default:
      return null;
  }
}

/** Where installing controller support on [pc] has got to, in words. */
export function controllerSupportStatus(c, pc) {
  if (!c) return null;
  switch (c.state) {
    case 'sent':
      return { text: t('csSent'), running: true };
    case 'downloading':
      return { text: t('csDownloading'), running: true };
    case 'approval':
      return { text: t('csApproval', { pc }), running: true };
    case 'installing':
      return { text: t('csInstalling'), running: true };
    case 'done':
      return { text: t('csDone'), detail: c.detail || '' };
    case 'failed':
      return { text: t('csFailed'), failed: true, detail: c.detail || '' };
    default:
      return null;
  }
}
