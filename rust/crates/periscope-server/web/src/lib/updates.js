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
