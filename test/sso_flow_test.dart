import 'dart:io';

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
  setUp(() => flow.forceLink = false);

  test('the token comes back on this computer\'s own loopback', () async {
    Uri? asked;
    flow.open = (uri) async {
      asked = uri;
      final back = Uri.parse(uri.queryParameters['return']!);
      await _get(back.replace(queryParameters: {'token': 'abc123'}));
      return true;
    };
    final token = await flow.run('periscope.example.com', provider);
    expect(token, 'abc123');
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
        back.replace(path: '/other', queryParameters: {'token': 'nope'}),
      );
      await _get(back.replace(queryParameters: {'token': 'real'}));
      return true;
    };
    expect(await flow.run('periscope.example.com', provider), 'real');
  });

  test('on Android it waits for the link the app is opened with', () async {
    flow.forceLink = true;
    flow.open = (uri) async {
      expect(uri.queryParameters.containsKey('return'), isFalse);
      Future<void>.delayed(Duration.zero, () {
        flow.deliver(Uri.parse('periscope://oidc-callback/?token=xyz'));
      });
      return true;
    };
    expect(await flow.run('periscope.example.com', provider), 'xyz');
  });

  test('the callback link is recognized', () {
    expect(SsoFlow.isCallback('periscope://oidc-callback/?token=a'), isTrue);
    expect(SsoFlow.isCallback('ssh://host'), isFalse);
  });
}
