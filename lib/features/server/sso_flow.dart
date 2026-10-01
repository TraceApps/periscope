import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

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
class SsoFlow {
  SsoFlow._();
  static final SsoFlow instance = SsoFlow._();

  static const Duration _wait = Duration(minutes: 5);

  /// Opens a page in the browser; replaced in tests.
  @visibleForTesting
  Future<bool> Function(Uri) open = (uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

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
    final done = await _go(address, provider, const <String, String>{});
    final token = done.queryParameters['token'];
    if (token == null || token.isEmpty) {
      throw ServerException(tr.serverSsoFailed);
    }
    return token;
  }

  /// Adds [provider]'s account to the person signed in ([ticket] is the
  /// server's one-time permission for it, see [PeriscopeServer.ssoLinkTicket]).
  Future<void> link(String address, SsoProvider provider, String ticket) async {
    final done = await _go(address, provider, <String, String>{
      'link': '1',
      'ticket': ticket,
    });
    if (done.queryParameters['linked'] != '1') {
      throw ServerException(tr.serverSsoFailed);
    }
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
          (uri.queryParameters.containsKey('token') ||
              uri.queryParameters.containsKey('linked') ||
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
