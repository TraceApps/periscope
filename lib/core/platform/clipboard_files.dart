import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Files on the system clipboard, as a file manager copies them: Dolphin's
/// or Nautilus' `text/uri-list` on Linux, Explorer's file list on Windows
/// (linux/runner/my_application.cc, windows/runner/flutter_window.cpp).
/// Flutter's own clipboard only has text.
class ClipboardFiles {
  ClipboardFiles._();

  /// Computers only: a phone copies files some other way, if at all.
  static bool get supported =>
      !kIsWeb && (Platform.isLinux || Platform.isWindows);

  static const MethodChannel _channel = MethodChannel(
    'app.periscope/clipboard',
  );

  /// Copies [paths] as a file manager does, for pasting there (Linux: the
  /// remote's files, from the folder that reads them on demand). Whether
  /// they went on the clipboard.
  static Future<bool> put(List<String> paths) async {
    if (!supported || paths.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('put', paths) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// The local paths of the files on the clipboard; empty for none.
  static Future<List<String>> read() async {
    if (!supported) return const <String>[];
    try {
      return await _channel.invokeListMethod<String>('files') ??
          const <String>[];
    } catch (_) {
      return const <String>[];
    }
  }
}
