import 'dart:io' show Platform;
import 'dart:async';
import '../help/get_help_screen.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../server/sso_flow.dart';
import '../shortcuts/launcher_shortcuts.dart';
import 'import_flow.dart';

/// Files opened or shared with Periscope on Android (a `.rdp` file tapped
/// in Files, Gmail or Drive), offered for import. MainActivity reads them;
/// this asks for the one that started the app and listens for later ones.
class IncomingFiles {
  IncomingFiles(this._context);

  /// The context to show the import from; the shell's, which lives as long
  /// as the app does.
  final BuildContext Function() _context;

  static const _channel = MethodChannel('app.periscope/intents');

  void start() {
    if (kIsWeb || !Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'opened') _show(call.arguments);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        _show(await _channel.invokeMethod<Object?>('takePending'));
      } catch (_) {}
    });
  }

  void _show(Object? file) {
    if (file is! Map) return;
    // A launcher shortcut or the Wake-on-LAN tile rather than a file.
    final shortcut = file['shortcut'];
    final host = file['host'];
    if (shortcut is String && host is String) {
      HostRequests.instance.add(
        shortcut == 'wake' ? HostRequestKind.wake : HostRequestKind.connect,
        host,
      );
      return;
    }
    final link = file['link'];
    if (link is String) {
      // A server's single sign-on coming back, not a machine.
      if (SsoFlow.isCallback(link)) {
        SsoFlow.instance.deliver(Uri.parse(link));
        return;
      }
      // Get Help, from a server's /help page on this phone.
      if (link.startsWith('periscope://help')) {
        final context = _context();
        if (context.mounted) unawaited(showGetHelp(context, link: link));
        return;
      }
      HostRequests.instance.add(HostRequestKind.link, link);
      return;
    }
    final name = file['name'];
    final bytes = file['bytes'];
    if (name is! String || bytes is! Uint8List) return;
    final context = _context();
    if (!context.mounted) return;
    importFromBytes(context, <(String, Uint8List)>[(name, bytes)]);
  }
}
