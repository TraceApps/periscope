/// A name from somewhere else (an SFTP server, another app's file picker)
/// made safe to use as one file in a local folder: path separators, `..`
/// and control characters can't take it anywhere but that folder.
String safeFileName(String name) {
  final cleaned = name
      .split(RegExp(r'[/\\]'))
      .last
      .replaceAll(RegExp(r'[\x00-\x1f:*?"<>|]'), '_')
      .trim();
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') return 'file';
  return cleaned;
}

/// Whether [name] (a new folder's, or a new name) has a path separator in
/// it: refused with filesNameNoSlash, as the web console's uploads.js
/// hasSeparator (the same cases in both tests).
bool nameHasSeparator(String name) => name.contains('/') || name.contains(r'\');
