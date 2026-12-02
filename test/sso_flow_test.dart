import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/server/sso_flow.dart';

Future<void> _get(Uri uri) async {
  final client = HttpClient();
  try {
    final r = await (await client.getUrl(uri)).close();
    await r.drain<void>();
  } finally {
    client.close(force: true);
  }
}

void main() {
  const provider = SsoProvider(3, 'Dex');
  final flow = SsoFlow.instance;
  setUp(() {
    flow.forceLink = false;
    flow.redeem = (base, code, verifier) async => 'session-for-$code';
  });

  test('the code comes back on this computer\'s own loopback', () async {
    Uri? asked;
    flow.open = (uri) async {
      asked = uri;
      final back = Uri.parse(uri.queryParameters['return']!);
      await _get(back.replace(queryParameters: {'code': 'abc123'}));
      return true;
    };
    final token = await flow.run('periscope.example.com', provider);
    expect(token, 'session-for-abc123');
    expect(asked!.path, '/auth/oidc/3/start');
    expect(asked!.queryParameters['app'], '1');
    expect(asked!.queryParameters['return'], startsWith('http://127.0.0.1:'));
  });

  test('what the server says went wrong is what is shown', () async {
    flow.open = (uri) async {
      final back = Uri.parse(uri.queryParameters['return']!);
      await _get(back.replace(queryParameters: {'error': 'Not allowed.'}));
      return true;
    };
    await expectLater(
      flow.run('periscope.example.com', provider),
      throwsA(
        isA<ServerException>().having(
          (e) => e.message,
          'message',
          'Not allowed.',
        ),
      ),
    );
  });

  test('a request that is not the redirect does not end the wait', () async {
    flow.open = (uri) async {
      final back = Uri.parse(uri.queryParameters['return']!);
      await _get(
        back.replace(path: '/other', queryParameters: {'code': 'nope'}),
      );
      await _get(back.replace(queryParameters: {'code': 'real'}));
      return true;
    };
    expect(
      await flow.run('periscope.example.com', provider),
      'session-for-real',
    );
  });

  test('on Android it waits for the link the app is opened with', () async {
    flow.forceLink = true;
    flow.open = (uri) async {
      expect(uri.queryParameters.containsKey('return'), isFalse);
      Future<void>.delayed(Duration.zero, () {
        flow.deliver(Uri.parse('periscope://oidc-callback/?code=xyz'));
      });
      return true;
    };
    expect(
      await flow.run('periscope.example.com', provider),
      'session-for-xyz',
    );
  });

  test('a session in the link itself is never taken', () async {
    // Anything can open periscope:// links: one carrying a session would
    // sign the app in to whoever made it.
    flow.forceLink = true;
    flow.open = (uri) async {
      Future<void>.delayed(Duration.zero, () {
        flow.deliver(Uri.parse('periscope://oidc-callback/?token=theirs'));
      });
      return true;
    };
    await expectLater(
      flow.run('periscope.example.com', provider),
      throwsA(isA<ServerException>()),
    );
  });

  test('signing in again is fresh only through this app\'s secret', () async {
    String? challenge;
    flow.open = (uri) async {
      expect(uri.queryParameters['reauth'], '1');
      expect(uri.queryParameters['ticket'], 't9');
      challenge = uri.queryParameters['challenge'];
      final back = Uri.parse(uri.queryParameters['return']!);
      await _get(back.replace(queryParameters: {'code': 'again'}));
      return true;
    };
    String? confirmed;
    flow.confirm = (base, code, verifier) async {
      expect(code, 'again');
      final hashed = base64Url
          .encode(sha256.convert(utf8.encode(verifier)).bytes)
          .replaceAll('=', '');
      expect(hashed, challenge);
      confirmed = base;
    };
    await flow.signInAgain('periscope.example.com', provider, 't9');
    expect(confirmed, 'https://periscope.example.com');
    expect(challenge, hasLength(43));
    // The old answer, a bare "confirmed" with no code, isn't believed.
    flow.open = (uri) async {
      final back = Uri.parse(uri.queryParameters['return']!);
      await _get(back.replace(queryParameters: {'confirmed': '1', 'code': ''}));
      return true;
    };
    await expectLater(
      flow.signInAgain('periscope.example.com', provider, 't10'),
      throwsA(isA<ServerException>()),
    );
  });

  test(
    'a one-time code is swapped for the session with the app\'s secret',
    () async {
      String? challenge;
      flow.open = (uri) async {
        challenge = uri.queryParameters['challenge'];
        final back = Uri.parse(uri.queryParameters['return']!);
        await _get(back.replace(queryParameters: {'code': 'once'}));
        return true;
      };
      String? asked;
      flow.redeem = (base, code, verifier) async {
        asked = base;
        expect(code, 'once');
        // The server only gives the session to whoever holds the secret
        // whose SHA-256 the app sent when it started.
        final hashed = base64Url
            .encode(sha256.convert(utf8.encode(verifier)).bytes)
            .replaceAll('=', '');
        expect(hashed, challenge);
        return 'the-session';
      };
      expect(await flow.run('periscope.example.com', provider), 'the-session');
      expect(asked, 'https://periscope.example.com');
      expect(challenge, hasLength(43));
    },
  );

  test('on Android the link carries the code too', () async {
    flow.forceLink = true;
    flow.open = (uri) async {
      Future<void>.delayed(Duration.zero, () {
        flow.deliver(Uri.parse('periscope://oidc-callback/?code=once'));
      });
      return true;
    };
    flow.redeem = (base, code, verifier) async => 'from-code';
    expect(await flow.run('periscope.example.com', provider), 'from-code');
  });

  test('adding a sign-in method comes back held for a yes, which only '
      'this app can give', () async {
    String? challenge;
    flow.open = (uri) async {
      expect(uri.queryParameters['link'], '1');
      expect(uri.queryParameters['ticket'], 't1');
      challenge = uri.queryParameters['challenge'];
      final back = Uri.parse(uri.queryParameters['return']!);
      await _get(back.replace(queryParameters: {'confirm': 'held'}));
      return true;
    };
    final held = await flow.link('periscope.example.com', provider, 't1');
    expect(held!.code, 'held');
    final hashed = base64Url
        .encode(sha256.convert(utf8.encode(held.verifier)).bytes)
        .replaceAll('=', '');
    expect(hashed, challenge);
    // A server from before the question added it at once.
    flow.open = (uri) async {
      final back = Uri.parse(uri.queryParameters['return']!);
      await _get(back.replace(queryParameters: {'linked': '1'}));
      return true;
    };
    expect(await flow.link('periscope.example.com', provider, 't2'), isNull);
  });

  test('the callback link is recognized', () {
    expect(SsoFlow.isCallback('periscope://oidc-callback/?token=a'), isTrue);
    expect(SsoFlow.isCallback('ssh://host'), isFalse);
  });
}
