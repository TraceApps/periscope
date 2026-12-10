// What the web file browser decides before sending, the same as the app:
// names with a path separator refused (lib/core/file_names.dart
// nameHasSeparator, the same cases in both tests), files over the server's
// limit refused before a byte goes, and leaving the page while files are
// on their way asked about first.

// Whether [name] has / or \ in it (a new folder's or a new name's):
// refused with filesNameNoSlash, as the app's.
export const hasSeparator = (name) => /[\\/]/.test(name);

// Whether a file of [size] bytes is over [most] (the server's limit, told
// with each folder; none told, none checked here).
export const overLimit = (size, most) => most != null && most > 0 && size > most;

// Whether [path] is a Windows computer's: a drive (C:\Users, C:/Users, or
// /C:/Users as Windows OpenSSH's SFTP spells it) or a network share. Names
// there are one whatever their capitals (the app's SftpBrowser.isWindowsPath;
// the same cases in both tests).
export const isWindowsPath = (path) => /^([A-Za-z]:|\\\\)|^\/[A-Za-z]:(\/|$)/.test(path ?? '');

// The names in a folder a file is about to be sent to, and whether each is
// a folder (the app's FolderNames, lib/features/files/upload_conflicts.dart;
// the same cases in both tests). [caseless]: a Windows computer's folder,
// where Report.pdf and report.pdf are one file.
export function folderNames(entries, caseless = false) {
  const key = (name) => (caseless ? name.toLowerCase() : name);
  const names = new Map();
  for (const e of entries ?? []) names.set(key(e.name), !!e.dir);
  const has = (name) => names.has(key(name));
  return {
    has,
    isFolder: (name) => names.get(key(name)) ?? false,
    add: (name) => { if (!has(name)) names.set(key(name), false); },
    // Whether a new name is someone else's: [old] is the thing being
    // renamed, whose own name (in other capitals too, where capitals don't
    // tell names apart) is free to it.
    takenBy: (name, old = null) => has(name) && !(old != null && (name === old || (caseless && name.toLowerCase() === old.toLowerCase()))),
    // "report (2).pdf", then "report (3).pdf": a name nothing there has.
    free(name) {
      const dot = name.lastIndexOf('.');
      const stem = dot > 0 ? name.slice(0, dot) : name;
      const ext = dot > 0 ? name.slice(dot) : '';
      let candidate = name;
      for (let n = 2; has(candidate); n++) candidate = `${stem} (${n})${ext}`;
      return candidate;
    },
  };
}

// One send's answers about names already taken (the app's UploadConflicts):
// [ask]({ name, other, canReplace, more }) answers { choice: 'replace' |
// 'keepBoth' | 'skip', rest } or null (put away: this one is skipped), and
// is asked for each until an answer is for the rest too. Nothing is ever
// replaced without an answer.
export function uploadConflicts(ask) {
  let rest = null;
  const self = {
    skipped: 0,
    // The name to send [name] under into a folder holding [taken]; null
    // when it's skipped.
    async nameFor(name, taken, more) {
      if (!taken.has(name)) { taken.add(name); return name; }
      const other = taken.free(name);
      // A folder can't be replaced by a file.
      const canReplace = !taken.isFolder(name);
      let choice = rest;
      if (choice == null || (choice === 'replace' && !canReplace)) {
        const answer = await ask({ name, other, canReplace, more });
        choice = answer?.choice ?? 'skip';
        if (answer?.rest) rest = choice;
      }
      if (choice === 'replace') return name;
      if (choice === 'keepBoth') { taken.add(other); return other; }
      self.skipped++;
      return null;
    },
  };
  return self;
}

// Everything with transfers under way, each a function saying whether it
// has one now.
const sources = new Set();

// [going] counts while it's registered; the function returned forgets it.
export function watchTransfers(going) {
  sources.add(going);
  return () => sources.delete(going);
}

export const transfersGoing = () => [...sources].some((going) => going());

// Whether to go on leaving the page: yes with nothing on its way, else as
// [ask] answers [message] (the browser's confirm by default).
export function mayLeave(message, ask = (m) => globalThis.confirm(m)) {
  return !transfersGoing() || ask(message);
}

// Closing or reloading the tab mid-transfer: the browser asks first (its
// own words; a page can't set them), as the viewer does.
if (typeof addEventListener === 'function') {
  addEventListener('beforeunload', (e) => {
    if (transfersGoing()) e.preventDefault();
  });
}
