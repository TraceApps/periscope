import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';

/// The folder in an OSC 7 report (`file://host/path`, percent-encoded),
/// which fish, and bash or zsh set up for it, send after every command.
String? folderFromOsc7(List<String> args) {
  final uri = Uri.tryParse(args.join(';'));
  if (uri == null || uri.scheme != 'file' || uri.path.isEmpty) return null;
  return Uri.decodeFull(uri.path);
}

/// Finds the folder the interactive shell is in, for shells that don't
/// report it. The shell and this command are both children of the one sshd
/// process serving the connection; the shell is the one with a terminal.
/// Linux only (/proc); elsewhere it prints nothing.
const String shellFolderCommand =
    r'p=$(ps -o pid=,tty= --ppid $PPID 2>/dev/null | '
    r"awk '$2 != "
    '"?"'
    r" {print $1; exit}'); "
    r'[ -n "$p" ] && readlink "/proc/$p/cwd"';

/// Asks [client], the terminal's own connection, where its shell is.
Future<String?> shellFolder(SSHClient client) async {
  try {
    final out = await client
        .run(shellFolderCommand)
        .timeout(const Duration(seconds: 3));
    final path = utf8.decode(out, allowMalformed: true).trim();
    return path.startsWith('/') && !path.contains('\n') ? path : null;
  } catch (_) {
    return null;
  }
}
