import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../core/platform/user_agent.dart';
import '../../l10n/l10n.dart';
import 'periscope_server.dart';

/// Signing in through a server's single sign-on provider: the provider's
/// page opens in the browser (where the password manager and passkeys
/// are), and the server hands a session back to the app.
///
/// How it's handed back depends on the platform. Android receives the
/// `periscope://oidc-callback/` link ([deliver], from MainActivity). Linux
/// and Windows listen for a moment on this computer's own loopback, a port
/// of the app's choosing that the server only ever redirects to (it checks
/// the address is loopback, so a token can't be sent anywhere else).
///
/// Either way the link carries a one-time code, not the session: any app
/// can claim `periscope://`, so the session is collected afterwards with a
/// secret only this app holds (it sends the server that secret's SHA-256
/// when it starts, PKCE-style, see [run]).
class SsoFlow {
  SsoFlow._();
  static final SsoFlow instance = SsoFlow._();

  static const Duration _wait = Duration(minutes: 5);

  /// Opens a page in the browser; replaced in tests.
  @visibleForTesting
  Future<bool> Function(Uri) open = (uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  /// Swaps the one-time code at the server at [base] for the session;
  /// replaced in tests.
  @visibleForTesting
  Future<String> Function(String base, String code, String verifier) redeem =
      _redeem;

  /// Swaps the one-time code from signing in again for this app's session
  /// being fresh at the server at [base]; replaced in tests.
  @visibleForTesting
  Future<void> Function(String base, String code, String verifier) confirm =
      _confirm;

  static Future<String> _redeem(
    String base,
    String code,
    String verifier,
  ) async {
    final body = await _swap(base, code, verifier);
    final token = body?['token'];
    if (token is! String || token.isEmpty) {
      throw ServerException(tr.serverSsoFailed);
    }
    return token;
  }

  static Future<void> _confirm(
    String base,
    String code,
    String verifier,
  ) async {
    final body = await _swap(base, code, verifier);
    if (body?['confirmed'] != true) throw ServerException(tr.serverSsoFailed);
  }

  /// The server's answer to a one-time code and the secret it was started
  /// with (null when it said no).
  static Future<Map<String, Object?>?> _swap(
    String base,
    String code,
    String verifier,
  ) async {
    final http.Response r;
    try {
      r = await http
          .post(
            Uri.parse('$base/api/auth/redeem'),
            headers: <String, String>{
              'Content-Type': 'application/json',
              // Signed-In Devices names this sign-in by it.
              'User-Agent': periscopeUserAgent,
            },
            body: jsonEncode(<String, String>{
              'code': code,
              'verifier': verifier,
            }),
          )
          .timeout(const Duration(seconds: 15));
    } on Object {
      throw ServerException(tr.serverSsoFailed);
    }
    final body = r.statusCode == 200 ? jsonDecode(r.body) : null;
    return body is Map<String, Object?> ? body : null;
  }

  /// A random secret, and its SHA-256 for the server (both base64url).
  static ({String verifier, String challenge}) _secret() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    String b64(List<int> v) => base64Url.encode(v).replaceAll('=', '');
    final verifier = b64(bytes);
    return (
      verifier: verifier,
      challenge: b64(sha256.convert(utf8.encode(verifier)).bytes),
    );
  }

  Completer<Uri>? _link;
  HttpServer? _loopback;

  @visibleForTesting
  bool? forceLink;

  bool get _usesLink => forceLink ?? (!kIsWeb && Platform.isAndroid);

  /// Android's callback link, from the intent that opened the app.
  void deliver(Uri link) {
    final waiting = _link;
    if (waiting != null && !waiting.isCompleted) waiting.complete(link);
  }

  /// Whether [link] is the callback.
  static bool isCallback(String link) =>
      link.startsWith('periscope://oidc-callback');

  /// Opens [provider]'s sign-in on the server at [address] and waits for
  /// the session token it brings back; throws [ServerException] with why
  /// not (declined, ran out, closed).
  Future<String> run(String address, SsoProvider provider) async {
    final secret = _secret();
    final done = await _go(address, provider, <String, String>{
      'challenge': secret.challenge,
    });
    // Only ever a code this app's secret redeems: a session in the link
    // itself is never taken (anything can open periscope:// links, so one
    // could sign the app in to someone else's account).
    final code = done.queryParameters['code'];
    if (code == null || code.isEmpty) {
      throw ServerException(tr.serverSsoFailed);
    }
    return redeem(PeriscopeServer.normalize(address), code, secret.verifier);
  }

  /// Signs in at [provider] to add its account to the person signed in
  /// ([ticket] is the server's one-time permission for it, see
  /// [PeriscopeServer.ssoLinkTicket]). The server holds the account it
  /// came back with for a yes: the code to ask about it by, and the secret
  /// the yes must carry (null from a server from before the question,
  /// which added it at once).
  Future<({String code, String verifier})?> link(
    String address,
    SsoProvider provider,
    String ticket,
  ) async {
    final secret = _secret();
    final done = await _go(address, provider, <String, String>{
      'link': '1',
      'ticket': ticket,
      'challenge': secret.challenge,
    });
    final code = done.queryParameters['confirm'];
    if (code != null && code.isNotEmpty) {
      return (code: code, verifier: secret.verifier);
    }
    if (done.queryParameters['linked'] != '1') {
      throw ServerException(tr.serverSsoFailed);
    }
    return null;
  }

  /// Signs in again at [provider] as the person signed in ([ticket] as for
  /// [link]), to prove it's them: the server then lets this sign-in do
  /// what needs a fresh one (set a first password) for a while. It comes
  /// back with a one-time code that only this app's secret redeems, so a
  /// start link that reached someone else's browser makes nothing fresh.
  Future<void> signInAgain(
    String address,
    SsoProvider provider,
    String ticket,
  ) async {
    final secret = _secret();
    final done = await _go(address, provider, <String, String>{
      'reauth': '1',
      'ticket': ticket,
      'challenge': secret.challenge,
    });
    final code = done.queryParameters['code'];
    if (code == null || code.isEmpty) {
      throw ServerException(tr.serverSsoFailed);
    }
    await confirm(PeriscopeServer.normalize(address), code, secret.verifier);
  }

  Future<Uri> _go(
    String address,
    SsoProvider provider,
    Map<String, String> extra,
  ) async {
    await cancel();
    final base = PeriscopeServer.normalize(address);
    final Future<Uri> back;
    final String? returnTo;
    if (_usesLink) {
      final waiting = _link = Completer<Uri>();
      back = waiting.future;
      returnTo = null;
    } else {
      final server = _loopback = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      returnTo = 'http://127.0.0.1:${server.port}/done';
      back = _listen(server);
    }
    final start = Uri.parse('$base/auth/oidc/${provider.id}/start').replace(
      queryParameters: <String, String>{
        'app': '1',
        'return': ?returnTo,
        ...extra,
      },
    );
    try {
      if (!await open(start)) throw ServerException(tr.serverSsoNoBrowser);
      final Uri done;
      try {
        done = await back.timeout(_wait);
      } on TimeoutException {
        throw ServerException(tr.serverSsoTimedOut);
      }
      final error = done.queryParameters['error'];
      if (error != null && error.isNotEmpty) throw ServerException(error);
      return done;
    } finally {
      await cancel();
    }
  }

  /// Gives up waiting (the dialog closed, or a new attempt began).
  Future<void> cancel() async {
    final waiting = _link;
    _link = null;
    if (waiting != null && !waiting.isCompleted) {
      waiting.completeError(ServerException(tr.serverSsoCanceled));
    }
    final server = _loopback;
    _loopback = null;
    await server?.close(force: true);
  }

  /// The first request the browser makes to [server]: the server's redirect,
  /// answered with a page saying to go back to the app.
  Future<Uri> _listen(HttpServer server) {
    final done = Completer<Uri>();
    server.listen((request) async {
      final uri = request.uri;
      final ours =
          request.method == 'GET' &&
          uri.path == '/done' &&
          (uri.queryParameters.containsKey('code') ||
              uri.queryParameters.containsKey('linked') ||
              uri.queryParameters.containsKey('confirm') ||
              uri.queryParameters.containsKey('error'));
      request.response.headers
        ..contentType = ContentType.html
        ..set('Cache-Control', 'no-store')
        ..set('Referrer-Policy', 'no-referrer');
      if (!ours) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final failed = uri.queryParameters.containsKey('error');
      request.response.write(_page(failed));
      await request.response.close();
      if (!done.isCompleted) done.complete(uri);
    });
    return done.future;
  }

  String _page(bool failed) {
    final title = failed ? tr.serverSsoPageFailed : tr.serverSsoPageDone;
    final body = failed ? tr.serverSsoPageFailedBody : tr.serverSsoPageDoneBody;
    String esc(String v) => const HtmlEscape().convert(v);
    return '<!doctype html><meta charset="utf-8"><meta name="viewport" '
        'content="width=device-width,initial-scale=1"><title>Periscope</title>'
        '<style>:root{color-scheme:light dark}body{font:16px system-ui,sans-serif;'
        'display:grid;place-items:center;min-height:100vh;margin:0;text-align:center}'
        'main{max-width:22rem;padding:1.5rem}h1{font-size:1.25rem}</style>'
        '<main><h1>${esc(title)}</h1><p>${esc(body)}</p></main>';
  }
}
