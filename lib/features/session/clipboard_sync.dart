/// Keeps a remote session's clipboard and the local one in step.
///
/// Neither Flutter nor the platforms say when the local clipboard changes, so
/// the owner calls [check] at sensible moments (focus, resume) and this
/// decides whether there is anything new to send. Text that just arrived from
/// the remote is remembered so writing it locally is not mistaken for a local
/// copy and bounced straight back.
class ClipboardSync {
  ClipboardSync({required this.read, required this.send});

  final Future<String?> Function() read;
  final void Function(String text) send;

  String? _lastRemote;
  String? _lastSent;

  /// The remote clipboard changed to [text]. The caller writes it locally.
  void remoteChanged(String text) => _lastRemote = text;

  Future<void> check() async {
    final String? text;
    try {
      text = await read();
    } catch (_) {
      return;
    }
    if (text == null || text.isEmpty) return;
    if (text == _lastRemote || text == _lastSent) return;
    _lastSent = text;
    send(text);
  }
}
