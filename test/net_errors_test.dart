import 'dart:async';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/net_errors.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  String? d(Object e) => describeNetworkError(e, '198.51.100.2', 2222, l);

  test('refused, from Dart and from the Rust core', () {
    const dart = SocketException(
      'Connection refused',
      osError: OSError('Connection refused', 111),
    );
    expect(d(dart), contains('port 2222 at 198.51.100.2'));
    expect(
      d(
        'could not connect to 198.51.100.2:2222: Connection refused (os error 111)',
      ),
      contains('Nothing answered'),
    );
  });

  test('timeouts, and the server giving up', () {
    expect(d(TimeoutException('x')), contains("didn't answer"));
    expect(d('connection timed out (os error 110)'), contains("didn't answer"));
    // The server's own words for a web session (tests/net-errors.test.mjs).
    expect(
      d("198.51.100.2:2222 didn't answer in time."),
      startsWith("198.51.100.2:2222 didn't answer. It may be asleep"),
    );
  });

  test('an agent reached, then cut off by a router', () {
    const cut =
        'the agent at 203.0.113.40:28740 was reached, but the connection stopped '
        'after its first packets (from 198.51.100.10: Checking, Connected; 51 sent, 21 received)';
    expect(d(cut), contains('a router on the way drops the rest'));
    expect(mayBeAsleep(cut), isFalse);
  });

  test('names that do not resolve', () {
    expect(
      d(const SocketException('Failed host lookup: desk.lan')),
      contains("Couldn't find 198.51.100.2"),
    );
    expect(d('could not resolve desk:3389: failed'), contains("Couldn't find"));
  });

  test('no route', () {
    expect(d('No route to host (os error 113)'), contains('no route'));
  });

  test('anything else is left to the caller', () {
    expect(d('server ended the session: logoff'), isNull);
  });

  test('VNC refusals', () {
    expect(
      describeVncError(
        'could not start session: VNC Error with message: password check failed!',
        l,
      ),
      contains("didn't accept"),
    );
    expect(describeVncError('Wrong password', l), contains("didn't accept"));
    expect(
      describeVncError('Auth is required but no password provided', l),
      contains('needs a password'),
    );
    expect(
      describeVncError('Unknow VNC security type: 35', l),
      contains("doesn't support"),
    );
    expect(
      describeVncError(
        'VNC Error with message: needs a username: this server signs in '
        'with an account',
        l,
      ),
      contains('user account'),
    );
    expect(describeVncError('Channel closed', l), isNull);
  });

  test('only a machine that says nothing may be asleep', () {
    expect(mayBeAsleep(TimeoutException('x')), isTrue);
    expect(
      mayBeAsleep('could not connect: Connection timed out (os error 110)'),
      isTrue,
    );
    expect(mayBeAsleep('No route to host (os error 113)'), isTrue);
    expect(
      mayBeAsleep(
        const SocketException('x', osError: OSError('No route to host', 113)),
      ),
      isTrue,
    );
    // Refused means it's awake, with nothing on that port; a name that
    // doesn't resolve isn't a sleeping machine either.
    expect(mayBeAsleep('Connection refused (os error 111)'), isFalse);
    expect(mayBeAsleep('Failed host lookup: nas.lan'), isFalse);
    // The server's own words when a host says nothing (gateway.rs), as the
    // web console's net-errors.test.mjs has them.
    expect(mayBeAsleep("192.0.2.5:22 didn't answer in time."), isTrue);
    expect(mayBeAsleep(''), isFalse);
  });

  test('a sign-in turned down is told from a lost connection, with the '
      'same signs as the server', () {
    for (final refused in <String>[
      'Wrong password',
      'authentication failed: bad login',
      'Auth is required but no password provided',
      'needs a username: this server signs in with an account',
      'CredSSP: the server refused the credentials',
      'STATUS_LOGON_FAILURE',
    ]) {
      expect(signInRefused(refused), isTrue, reason: refused);
    }
    for (final dropped in <String>[
      'connection timed out',
      'Connection refused (os error 111)',
      'input failed: Broken pipe',
      'session error: bad data',
    ]) {
      expect(signInRefused(dropped), isFalse, reason: dropped);
    }
    // The server's list (the web desktop page's sessions), sign for sign.
    final server = File(
      'rust/crates/periscope-server/src/screen.rs',
    ).readAsStringSync();
    final app = File('lib/core/net_errors.dart').readAsStringSync();
    final signs = RegExp(r'\["wrong password"[^\]]*\]').firstMatch(server)![0]!;
    for (final sign in RegExp('"([^"]+)"').allMatches(signs)) {
      expect(app, contains("'${sign[1]}'"), reason: sign[1]);
    }
  });

  test('an RDP failure code in plain words, as the web console words it', () {
    // As periscope-rdp's failure.rs sends them.
    const nla =
        '[rdp:nla-required] negotiation failed: negotiation failure: CredSSP '
        'enhanced RDP security required by server';
    expect(
      describeRdpError(nla, 'Desk', l),
      startsWith('Desk requires NLA (Network Level Authentication). Set '
          'Authentication to Automatic or NLA'),
    );
    expect(splitRdpFailure(nla).$2, startsWith('negotiation failed'));
    // A settings mismatch isn't a sign-in turned down, but isn't retried.
    expect(signInRefused(nla), isFalse);
    expect(rdpFailureFinal(nla), isTrue);
    const wrong =
        '[rdp:wrong-password] could not finalize connection: CredSSP: '
        'InvalidToken; status is STATUS_LOGON_FAILURE [0xc000006d]';
    expect(describeRdpError(wrong, 'Desk', l), startsWith('Desk turned down'));
    expect(signInRefused(wrong), isTrue);
    expect(rdpFailureFinal('[rdp:tls] TLS failed: eof'), isFalse);
    expect(rdpFailureFinal('[rdp:gateway] gateway refused'), isFalse);
    for (final code in <String>[
      'nla-required',
      'tls-required',
      'old-security-only',
      'entra-required',
      'client-certificate',
      'no-server-certificate',
      'wrong-password',
      'password-expired',
      'account-locked',
      'account-disabled',
      'not-allowed',
      'licensing',
      'tls',
      'gateway',
      'gateway-sign-in',
      'gateway-denied',
      'gateway-unreachable',
    ]) {
      expect(describeRdpError('[rdp:$code] x', 'Desk', l), contains('Desk'),
          reason: code);
    }
    // The computer's reason for ending, after the words that say it did.
    const other =
        'server ended the session: [rdp:ended-other-connection] [Protocol '
        'independent error] Another user connected to the server';
    expect(
      describeRdpError(other, 'Desk', l),
      'Someone else connected to Desk, which ended this session.',
    );
    expect(
      splitRdpFailure(other).$2,
      startsWith('server ended the session: [Protocol independent error]'),
    );
    for (final code in <String>[
      'ended-other-connection',
      'ended-idle',
      'ended-time-limit',
      'ended-signed-out',
      'ended-by-admin',
      'ended-shutdown',
    ]) {
      expect(describeRdpError('x: [rdp:$code] y', 'Desk', l), contains('Desk'),
          reason: code);
    }
    // No code: left to the other descriptions.
    expect(describeRdpError('Connection refused', 'Desk', l), isNull);
    expect(splitRdpFailure('Connection refused'), (null, 'Connection refused'));
  });
}
