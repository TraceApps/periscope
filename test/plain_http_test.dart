import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/server/plain_http.dart';

void main() {
  test('http:// to the internet is in the clear; to a home network or https it is not', () {
    expect(sendsInTheClear('http://203.0.113.5:28740'), isTrue);
    expect(sendsInTheClear('http://periscope.example.com'), isTrue);
    expect(sendsInTheClear('HTTP://198.51.100.9'), isTrue);
    expect(sendsInTheClear('http://[2001:db8::1]:28740'), isTrue);
    // This computer, private networks, Tailscale, local names.
    for (final a in <String>[
      'http://127.0.0.1:28740',
      'http://localhost:28740',
      'http://192.168.1.20:28740',
      'http://10.1.2.3',
      'http://172.20.0.4',
      'http://169.254.10.10',
      'http://100.101.102.103',
      'http://[fd12:3456::1]',
      'http://[::1]:28740',
      'http://nas:28740',
      'http://periscope.local',
      'http://box.home.arpa',
      'http://desk.tail1234.ts.net',
    ]) {
      expect(sendsInTheClear(a), isFalse, reason: a);
    }
    // https://, or no scheme (taken as https://).
    expect(sendsInTheClear('https://203.0.113.5'), isFalse);
    expect(sendsInTheClear('203.0.113.5:28740'), isFalse);
    expect(sendsInTheClear('http://'), isFalse);
  });

  test('a failed HTTPS handshake says what is wrong and what to do', () {
    expect(
      PeriscopeServer.tlsProblem(
        const HandshakeException(
          'Handshake error in client',
          OSError('CERTIFICATE_VERIFY_FAILED: self signed certificate(handshake.cc:297)'),
        ),
      ),
      startsWith("This device doesn't trust the server's certificate"),
    );
    expect(
      PeriscopeServer.tlsProblem(
        const HandshakeException(
          'Handshake error in client',
          OSError('WRONG_VERSION_NUMBER(tls_record.cc:127)'),
        ),
      ),
      "The server didn't answer over HTTPS. If it isn't set up for HTTPS, "
      'start its address with http://.',
    );
  });
}
