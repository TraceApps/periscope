/** What an agent's update has got to, in words, from `device.update`
 *  ({ state, percent, detail }) as the agent said it. */
export function updateStatus(u) {
  if (!u) return null;
  switch (u.state) {
    case 'sent':
      return { text: 'Update sent, waiting for it to start…' };
    case 'downloading':
      return { text: u.percent == null ? 'Downloading the update…' : `Downloading the update ${u.percent}%`, percent: u.percent };
    case 'verifying':
      return { text: 'Checking the download…' };
    case 'waiting':
      return { text: 'Update ready; waiting until nobody is connected' };
    case 'installing':
      return { text: 'Installing, then restarting…' };
    case 'failed':
      return { text: 'Update failed', failed: true, detail: u.detail || '' };
    default:
      return null;
  }
}
