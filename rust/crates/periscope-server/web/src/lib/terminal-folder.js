// The folder a shell reports it's in (OSC 7: "file://host/path"), as the
// app's folderFromOsc7 (terminal_folder.dart, the same cases in
// tests/terminal-folder.test.mjs and test/terminal_folder_test.dart). Null
// for anything else.
export function folderFromOsc7(data) {
  try {
    const url = new URL(String(data ?? ''));
    if (url.protocol !== 'file:' || !url.pathname) return null;
    return decodeURIComponent(url.pathname);
  } catch {
    return null;
  }
}
