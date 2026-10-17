// A second's tick for the help page's screen sharing (help-device.js): a
// worker's timer keeps time while the tab is hidden, where the page's own
// are slowed.
let timer = null;
onmessage = () => {
  timer ??= setInterval(() => postMessage(0), 1000);
};
