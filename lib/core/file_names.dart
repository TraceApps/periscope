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

/// A file name made from a host's label (a screenshot's, a recording's): a
/// slash in it is kept as a dash rather than cutting the label short, and
/// what Windows refuses in a name (a Quick Connect host's "address:port",
/// an IPv6 address) becomes "_".
String labelFileName(String label) =>
    safeFileName(label.replaceAll(RegExp(r'[/\\]'), '-'));

/// Whether [name] (a new folder's, or a new name) has a path separator in
/// it: refused with filesNameNoSlash, as the web console's uploads.js
/// hasSeparator (the same cases in both tests).
bool nameHasSeparator(String name) => name.contains('/') || name.contains(r'\');
