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
