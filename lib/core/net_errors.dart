import 'dart:async';
import 'dart:io';

import '../l10n/l10n.dart';

/// What went wrong reaching [host]:[port], in words a person can act on,
/// or null when [error] is not one of the common network failures (the
/// caller then shows it as is).
///
/// Takes an exception from Dart, or the text of one from the Rust core,
/// which reports the OS error in its message ("Connection refused (os
/// error 111)").
String? describeNetworkError(
  Object error,
  String host,
  int port,
  AppLocalizations l,
) {
  final text = error is SocketException
      ? '${error.message} ${error.osError?.message ?? ''} ${error.osError?.errorCode ?? ''}'
      : '$error';
  final lower = text.toLowerCase();
  final code = error is SocketException ? error.osError?.errorCode : null;
  final endpoint = '$host:$port';
  // An agent reached, then cut off: a router on the way drops the rest.
  if (lower.contains('stopped after its first packets')) {
    return l.netCutShort(host);
  }
  if (lower.contains('connection refused') || code == 111 || code == 10061) {
    return l.netRefused(host, '$port');
  }
  if (error is TimeoutException ||
      lower.contains('timed out') ||
      lower.contains('timeout') ||
      lower.contains("didn't answer in time") ||
      code == 110 ||
      code == 10060) {
    return l.netTimedOut(endpoint);
  }
  if (lower.contains('failed host lookup') ||
      lower.contains('no address associated') ||
      lower.contains('name or service not known') ||
      lower.contains('could not resolve') ||
      lower.contains('did not resolve')) {
    return l.netNotFound(host);
  }
  if (lower.contains('no route to host') ||
      lower.contains('network is unreachable') ||
      code == 113 ||
      code == 101) {
    return l.netUnreachable(host);
  }
  if (lower.contains('connection reset') || code == 104) {
    return l.netReset(host);
  }
  return null;
}

/// Whether [error] is a machine not answering at all (timed out, no route
/// to it), which a sleeping machine does, so waking it may help. Not a
/// refusal: a machine that refuses a connection is awake, and not a name
/// that doesn't resolve.
bool mayBeAsleep(Object error) {
  final code = error is SocketException ? error.osError?.errorCode : null;
  final lower = '$error'.toLowerCase();
  return error is TimeoutException ||
      lower.contains('timed out') ||
      lower.contains('timeout') ||
      lower.contains('no route to host') ||
      lower.contains('host is unreachable') ||
      code == 110 ||
      code == 10060 ||
      code == 113 ||
      code == 10065;
}

/// A VNC server's refusal in plain words, or null for anything else.
/// Whether [message] (the protocol's own words) is the computer turning the
/// sign-in down: a wrong or changed password, a missing username, an
/// account that may not sign in. Never retried by itself. The same signs
/// as the server's `sign_in_refused` (screen.rs), for the web desktop page.
bool signInRefused(String message) {
  final lower = message.toLowerCase();
  return const <String>[
    'wrong password',
    'password check failed',
    'authentication failed',
    'no password provided',
    'needs a username',
    'credssp',
    'logon',
    'access denied',
    'sspi',
  ].any(lower.contains);
}

String? describeVncError(String message, AppLocalizations l) {
  final lower = message.toLowerCase();
  if (lower.contains('wrong password') ||
      lower.contains('password check failed') ||
      lower.contains('authentication failed')) {
    return l.vncWrongPassword;
  }
  if (lower.contains('no password provided')) return l.vncNeedsPassword;
  if (lower.contains('needs a username')) return l.vncNeedsUsername;
  if (lower.contains('security type')) return l.vncUnsupportedSecurity;
  return null;
}
