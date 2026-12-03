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
/// that doesn't resolve. The same rules as the web console's
/// (net-errors.js mayBeAsleep).
bool mayBeAsleep(Object error) {
  final code = error is SocketException ? error.osError?.errorCode : null;
  final lower = '$error'.toLowerCase();
  return error is TimeoutException ||
      lower.contains('timed out') ||
      lower.contains('timeout') ||
      // The Periscope Server's own words when a host says nothing.
      lower.contains("didn't answer in time") ||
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
  final (code, _) = splitRdpFailure(message);
  if (code != null) return _rdpRefusals.contains(code);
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

/// An RDP failure's code at the front of its text (`[rdp:<code>] `, put
/// there by periscope-rdp's failure.rs), and the protocol's own words behind
/// it, for Details.
(String?, String) splitRdpFailure(String message) {
  // At the front of a failure, or after the words that say the computer
  // ended the session.
  final m = RegExp(r'\[rdp:([a-z-]+)\] ').firstMatch(message);
  return m == null
      ? (null, message)
      : (m.group(1), message.replaceRange(m.start, m.end, ''));
}

/// The codes that are the computer turning the sign-in down.
const _rdpRefusals = <String>{
  'wrong-password',
  'password-expired',
  'account-locked',
  'account-disabled',
  'not-allowed',
};

/// Whether trying again by itself can't help (periscope-rdp's `is_final`):
/// every coded failure but a broken secure connection or a gateway.
bool rdpFailureFinal(String message) {
  final (code, _) = splitRdpFailure(message);
  return code != null &&
      code != 'tls' &&
      code != 'gateway' &&
      code != 'gateway-unreachable' &&
      code != 'ended-shutdown';
}

/// An RDP failure in plain words with the way forward, or null when it has
/// no code (the caller then tries the other descriptions). The same words
/// as the web console's, from the same strings.
String? describeRdpError(String message, String host, AppLocalizations l) {
  final (code, _) = splitRdpFailure(message);
  return switch (code) {
    'nla-required' => l.rdpErrNlaRequired(host),
    'tls-required' => l.rdpErrTlsRequired(host),
    'old-security-only' => l.rdpErrOldSecurityOnly(host),
    'entra-required' => l.rdpErrEntraRequired(host),
    'client-certificate' => l.rdpErrClientCertificate(host),
    'no-server-certificate' => l.rdpErrNoServerCertificate(host),
    'wrong-password' => l.rdpErrWrongPassword(host),
    'password-expired' => l.rdpErrPasswordExpired(host),
    'account-locked' => l.rdpErrAccountLocked(host),
    'account-disabled' => l.rdpErrAccountDisabled(host),
    'not-allowed' => l.rdpErrNotAllowed(host),
    'licensing' => l.rdpErrLicensing(host),
    'tls' => l.rdpErrTls(host),
    'gateway' => l.rdpErrGateway(host),
    'gateway-sign-in' => l.rdpErrGatewaySignIn(host),
    'gateway-denied' => l.rdpErrGatewayDenied(host),
    'gateway-unreachable' => l.rdpErrGatewayUnreachable(host),
    'ended-other-connection' => l.rdpEndOtherConnection(host),
    'ended-idle' => l.rdpEndIdle(host),
    'ended-time-limit' => l.rdpEndTimeLimit(host),
    'ended-signed-out' => l.rdpEndSignedOut(host),
    'ended-by-admin' => l.rdpEndByAdmin(host),
    'ended-shutdown' => l.rdpEndShutdown(host),
    _ => null,
  };
}
