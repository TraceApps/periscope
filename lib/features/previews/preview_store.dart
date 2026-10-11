import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Small pictures of each host's desktop as it was last seen, for the host
/// list. One PNG per host, beside the host list, deleted with the host.
class PreviewStore extends ChangeNotifier {
  PreviewStore({@visibleForTesting this.directoryOverride});

  @visibleForTesting
  final Directory? directoryOverride;

  final Map<String, Uint8List?> _cache = <String, Uint8List?>{};

  /// A host's picture as the Periscope Server keeps it (from its web
  /// desktop), for a host this device has none of yet; null when this
  /// device isn't keeping its hosts in step with a server.
  Future<Uint8List?> Function(String hostId)? fromServer;

  /// When the server was last asked for each host's picture: asked again
  /// after [askServerEvery], for one it had none of (or only its own of), so
  /// a picture from the web desktop, or a newer one, shows without a restart.
  final Map<String, DateTime> _askedServer = <String, DateTime>{};
  final Set<String> _local = <String>{};
  static const Duration askServerEvery = Duration(minutes: 2);
  @visibleForTesting
  DateTime Function() now = DateTime.now;
  final Map<String, String?> _text = <String, String?>{};
  Directory? _dir;

  Future<Directory> _directory() async {
    final base = directoryOverride ?? await getApplicationSupportDirectory();
    final dir = _dir ??= Directory(
      '${base.path}${Platform.pathSeparator}previews',
    );
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  File _file(Directory dir, String hostId) =>
      File('${dir.path}${Platform.pathSeparator}$hostId.png');

  /// The preview for [hostId] if one is loaded; starts loading it otherwise
  /// and notifies when it arrives.
  Uint8List? previewFor(String hostId) {
    if (_cache.containsKey(hostId)) {
      final asked = _askedServer[hostId];
      if (!_local.contains(hostId) &&
          fromServer != null &&
          asked != null &&
          now().difference(asked) >= askServerEvery) {
        _askServer(hostId);
      }
      return _cache[hostId];
    }
    _cache[hostId] = null;
    _load(hostId);
    return null;
  }

  Future<void> _load(String hostId) async {
    try {
      final f = _file(await _directory(), hostId);
      if (f.existsSync()) {
        _local.add(hostId);
        _cache[hostId] = await f.readAsBytes();
        notifyListeners();
        return;
      }
    } catch (_) {}
    // None here: the server's, from the web desktop, if it has one.
    await _askServer(hostId);
  }

  Future<void> _askServer(String hostId) async {
    final ask = fromServer;
    if (ask == null) return;
    _askedServer[hostId] = now();
    try {
      final remote = await ask(hostId);
      // Not if it was forgotten, or this device took its own, meanwhile.
      if (remote == null ||
          !_cache.containsKey(hostId) ||
          _local.contains(hostId)) {
        return;
      }
      _cache[hostId] = remote;
      notifyListeners();
    } catch (_) {}
  }

  File _textFile(Directory dir, String hostId) =>
      File('${dir.path}${Platform.pathSeparator}$hostId.txt');

  /// A terminal host's screen as last seen, as text; starts loading it
  /// otherwise and notifies when it arrives.
  String? textFor(String hostId) {
    if (_text.containsKey(hostId)) return _text[hostId];
    _text[hostId] = null;
    _loadText(hostId);
    return null;
  }

  Future<void> _loadText(String hostId) async {
    try {
      final f = _textFile(await _directory(), hostId);
      if (!f.existsSync()) return;
      _text[hostId] = await f.readAsString();
      notifyListeners();
    } catch (_) {}
  }

  /// Saves the last lines of a terminal as the host's preview.
  Future<void> saveText(String hostId, String text) async {
    if (_text[hostId] == text) return;
    _text[hostId] = text;
    notifyListeners();
    try {
      final f = _textFile(await _directory(), hostId);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  /// Saves raw RGBA as the host's preview.
  Future<void> save(
    String hostId,
    int width,
    int height,
    Uint8List rgba,
  ) async {
    final png = await encodePng(width, height, rgba);
    if (png == null) return;
    final dir = await _directory();
    final f = _file(dir, hostId);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(png, flush: true);
    await tmp.rename(f.path);
    _local.add(hostId);
    _cache[hostId] = png;
    notifyListeners();
  }

  Future<void> forget(String hostId) async {
    _cache.remove(hostId);
    _text.remove(hostId);
    _local.remove(hostId);
    _askedServer.remove(hostId);
    try {
      final dir = await _directory();
      for (final f in <File>[_file(dir, hostId), _textFile(dir, hostId)]) {
        if (f.existsSync()) await f.delete();
      }
    } catch (_) {}
    notifyListeners();
  }

  static Future<Uint8List?> encodePng(
    int width,
    int height,
    Uint8List rgba,
  ) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    return data?.buffer.asUint8List();
  }
}
