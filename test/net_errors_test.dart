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
      d('could not connect to 198.51.100.2:2222: Connection refused (os error 111)'),
      contains('Nothing answered'),
    );
  });

  test('timeouts', () {
    expect(d(TimeoutException('x')), contains("didn't answer"));
    expect(d('connection timed out (os error 110)'), contains("didn't answer"));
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
}
