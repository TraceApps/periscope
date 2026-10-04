/** What an agent's update has got to, in words, from `device.update`
 *  ({ state, percent, detail }) as the agent said it. */
export function updateStatus(u) {
  if (!u) return null;
  switch (u.state) {
    case 'sent':
      return u.silent
        ? { text: 'Update sent. This agent is too old to report progress; it restarts by itself when done.' }
        : { text: 'Update sent, waiting for it to start…' };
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

/** Where installing the virtual display driver on [pc] has got to, in words. */
export function displaySupportStatus(c) {
  if (!c) return null;
  switch (c.state) {
    case 'sent':
      return { text: 'Sent, waiting for it to start…', running: true };
    case 'downloading':
      return { text: 'Downloading the driver…', running: true };
    case 'installing':
      return { text: 'Installing the driver…', running: true };
    case 'done':
      return { text: 'Virtual display installed', detail: c.detail || '' };
    case 'failed':
      return { text: "Couldn't install the virtual display", failed: true, detail: c.detail || '' };
    default:
      return null;
  }
}

/** Where installing controller support on [pc] has got to, in words. */
export function controllerSupportStatus(c, pc) {
  if (!c) return null;
  switch (c.state) {
    case 'sent':
      return { text: 'Sent, waiting for it to start…', running: true };
    case 'downloading':
      return { text: 'Downloading the driver…', running: true };
    case 'approval':
      return { text: `Waiting for an administrator to approve it on ${pc}…`, running: true };
    case 'installing':
      return { text: 'Installing the driver…', running: true };
    case 'done':
      return { text: 'Controller support installed', detail: c.detail || '' };
    case 'failed':
      return { text: "Couldn't install controller support", failed: true, detail: c.detail || '' };
    default:
      return null;
  }
}
