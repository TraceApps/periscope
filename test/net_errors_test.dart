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
        'the agent at 192.0.2.4:28740 was reached, but the connection stopped '
        'after its first packets (from 198.51.100.159: Checking, Connected; 51 sent, 21 received)';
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
  });
}
