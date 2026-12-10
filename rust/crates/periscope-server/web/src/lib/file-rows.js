// A folder's rows, as every file browser shows them: the app's
// (lib/features/files/file_rows.dart) and the browser viewer's (its
// <file-rows> block) are the same rules, held to the same cases
// (design/file-rows-cases.json, tests/file-rows.test.mjs).

/** The columns a folder can be sorted by. */
export const SORT_KEYS = ['name', 'size', 'modified'];

/** How a column sorts when it's first clicked: names A to Z, the biggest
 *  and the newest first. */
const FIRST = { name: 'asc', size: 'desc', modified: 'desc' };

/** A sort as kept ("size:desc"); anything else is by name, A to Z. */
export function parseSort(text) {
  const [key, dir] = String(text ?? '').split(':');
  return SORT_KEYS.includes(key) && (dir === 'asc' || dir === 'desc') ? { key, dir } : { key: 'name', dir: 'asc' };
}

/** The sort after [key]'s column is clicked: turned around when it's the
 *  one sorted already, else that column its first way. */
export function nextSort(current, key) {
  if (current.key === key) return { key, dir: current.dir === 'asc' ? 'desc' : 'asc' };
  return { key, dir: FIRST[key] };
}

const lower = (s) => s.toLowerCase();
const byName = (a, b) => (lower(a.name) < lower(b.name) ? -1 : lower(a.name) > lower(b.name) ? 1 : a.name < b.name ? -1 : a.name > b.name ? 1 : 0);

/** [entries] in [sort]'s order: folders first, ties by name A to Z. A
 *  folder has no size, so by size folders go by name. */
export function sortRows(entries, sort) {
  const flip = sort.dir === 'desc' ? -1 : 1;
  const value = (e) => (sort.key === 'size' ? (e.dir ? null : e.size ?? 0) : sort.key === 'modified' ? e.modified ?? -Infinity : null);
  return [...entries].sort((a, b) => {
    if (!!a.dir !== !!b.dir) return a.dir ? -1 : 1;
    if (sort.key === 'name') return flip * byName(a, b);
    const va = value(a), vb = value(b);
    if (va === null || vb === null || va === vb) return byName(a, b);
    return flip * (va < vb ? -1 : 1);
  });
}

// A file's icon by its kind.
const KINDS = [
  [['png', 'jpg', 'jpeg', 'gif', 'webp', 'svg'], 'file-image'],
  [['mp4', 'mkv', 'mov', 'webm'], 'file-video'],
  [['mp3', 'flac', 'ogg', 'wav', 'm4a'], 'music-note'],
  [['zip', 'gz', 'xz', 'zst', 'tar', '7z'], 'file-zip'],
  [['sh', 'py', 'rs', 'dart', 'js', 'ts', 'c', 'go'], 'code'],
  [['pdf'], 'file-pdf'],
];
/** The icon for a file named [name]. */
export function fileIcon(name) {
  const ext = name.includes('.') ? name.split('.').pop().toLowerCase() : '';
  return KINDS.find(([exts]) => exts.includes(ext))?.[1] ?? 'file';
}

/** A path as steps back to the top, each opening its folder: "/" then each
 *  folder, or a Windows drive ("C:") then each folder, joined with [sep]. */
export function crumbsOf(path) {
  // A Windows computer's by its shape alone (a drive first, or a network
  // share's \\): a backslash in a Linux folder's name is part of the name.
  const share = path.startsWith('\\\\');
  const windows = share || /^[A-Za-z]:/.test(path);
  const sep = windows ? '\\' : '/';
  const parts = path.split(windows ? /[\\/]+/ : /\/+/).filter(Boolean);
  // A share's first step is the server and the share together.
  if (share && parts.length) parts.unshift(`\\\\${parts.splice(0, 2).join('\\')}`);
  const crumbs = windows ? [] : [{ label: '/', to: '/' }];
  let at = windows ? '' : '/';
  for (const [i, p] of parts.entries()) {
    at = windows && i === 0 ? `${p}\\` : at.endsWith(sep) ? at + p : at + sep + p;
    crumbs.push({ label: p, to: at });
  }
  return { sep, crumbs };
}

/** [name] in the folder [dir], in the folder's own spelling: a Windows
 *  computer's (crumbsOf) with its backslash, or the slash it was written
 *  with (C:/Users, /C:/Users); any other's with a slash, a backslash at
 *  its end being part of a name. As the app's SftpBrowser.join. */
export function joinPath(dir, name) {
  if (crumbsOf(dir).sep === '\\' || /^\/[A-Za-z]:(\/|$)/.test(dir)) {
    if (/[\\/]$/.test(dir)) return dir + name;
    return dir + (dir.includes('\\') ? '\\' : '/') + name;
  }
  return dir.endsWith('/') ? dir + name : `${dir}/${name}`;
}

/** A row's details on one line, as a phone shows them under the name:
 *  "3.0 MB · 5 min ago", a folder's time alone. */
export function rowMeta(e, { bytes, ago }) {
  return [e.dir || e.size == null ? '' : bytes(e.size), e.modified ? ago(e.modified) : ''].filter(Boolean).join(' · ');
}
