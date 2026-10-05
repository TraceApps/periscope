/// Keeps a remote session's clipboard and the local one in step.
///
/// Neither Flutter nor the platforms say when the local clipboard changes, so
/// the owner calls [check] at sensible moments (focus, resume, a timer while
/// in front) and this decides whether there is anything new to send. Text
/// that just arrived from the remote is remembered so writing it locally is
/// not mistaken for a local copy and bounced straight back.
///
/// Files come first: a file manager's copy also puts their paths on the
/// clipboard as text, and it's the files that are wanted. Files the remote
/// copied (served from [fromRemote]) are never offered back to it.
class ClipboardSync {
  ClipboardSync({
    required this.read,
    required this.send,
    this.readFiles,
    this.sendFiles,
    this.fromRemote,
  });

  final Future<String?> Function() read;
  final void Function(String text) send;

  /// The paths of the files on the local clipboard, empty for none; null
  /// where files don't go (VNC, a server without them, a phone).
  final Future<List<String>> Function()? readFiles;
  /// Done once they're on the remote's clipboard (an agent's take a moment
  /// to send), so a paste waits for them.
  final Future<void> Function(List<String> paths)? sendFiles;

  /// Whether [path] is one of the remote's own files, as this device serves
  /// them for pasting here.
  final bool Function(String path)? fromRemote;

  String? _lastRemote;
  String? _lastSent;
  String? _lastFiles;

  /// The remote clipboard changed to [text]. The caller writes it locally.
  void remoteChanged(String text) => _lastRemote = text;

  /// Sends what's copied here if it's new; true when something went.
  Future<bool> check() async {
    final readFiles = this.readFiles;
    final sendFiles = this.sendFiles;
    if (readFiles != null && sendFiles != null) {
      List<String> files;
      try {
        files = await readFiles();
      } catch (_) {
        files = const <String>[];
      }
      if (files.isNotEmpty) {
        final key = files.join('\n');
        if (key == _lastFiles) return false;
        _lastFiles = key;
        if (files.any(fromRemote ?? (_) => false)) return false;
        // What the remote pastes now is these, not text offered before.
        _lastSent = null;
        await sendFiles(files);
        return true;
      }
      _lastFiles = null;
    }

    final String? text;
    try {
      text = await read();
    } catch (_) {
      return false;
    }
    if (text == null || text.isEmpty) return false;
    if (text == _lastRemote || text == _lastSent) return false;
    _lastSent = text;
    send(text);
    return true;
  }
}
