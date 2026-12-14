import 'package:flutter/foundation.dart';

/// An Invite a Helper link, taken apart: the server it's for ([base]), the
/// help session's computer ([id]) and the one-time [code]. Read as the web
/// console reads one (web/src/lib/helper-invite.js), with the same cases
/// (design/helper-invite-cases.json): `{server}/connect/{id}?invite=CODE`,
/// or the sign-in page it leads to when signed out
/// (`{server}/?next=%2Fconnect%2F...`), pasted on its own or inside a
/// message.
@immutable
class HelperInviteLink {
  const HelperInviteLink({
    required this.base,
    required this.id,
    required this.code,
  });

  final String base;
  final int id;
  final String code;

  static final RegExp _code = RegExp(r'^[A-Za-z0-9_-]+$');

  /// [text] as a helper invite, or null.
  static HelperInviteLink? parse(String? text) {
    final url = RegExp(
      r'https?://\S+',
      caseSensitive: false,
    ).firstMatch((text ?? '').trim());
    if (url == null) return null;
    // Ending a sentence: "... ?invite=ab12." or "(https://...)".
    return _read(
      url.group(0)!.replaceFirst(RegExp(r'''[.,;:!?)\]>'"]+$'''), ''),
      again: false,
    );
  }

  static String? _decode(String s) {
    try {
      return Uri.decodeComponent(s);
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// The query's [key], decoded; null when it isn't there.
  static String? _param(String query, String key) {
    for (final part in query.split('&')) {
      final i = part.indexOf('=');
      final k = i < 0 ? part : part.substring(0, i);
      if (k == key) return _decode(i < 0 ? '' : part.substring(i + 1));
    }
    return null;
  }

  static HelperInviteLink? _read(String url, {required bool again}) {
    final hash = url.indexOf('#');
    if (hash >= 0) url = url.substring(0, hash);
    final q = url.indexOf('?');
    final path = q < 0 ? url : url.substring(0, q);
    final query = q < 0 ? '' : url.substring(q + 1);
    final m = RegExp(
      r'^(https?)://([^/]+)(/.*)?$',
      caseSensitive: false,
    ).firstMatch(path);
    if (m == null) return null;
    final origin = '${m.group(1)!.toLowerCase()}://${m.group(2)!.toLowerCase()}';
    final rest = m.group(3) ?? '';
    final at = RegExp(r'^(.*?)/connect/(\d{1,15})/?$').firstMatch(rest);
    if (at != null) {
      final code = _param(query, 'invite');
      if (code == null || !_code.hasMatch(code)) return null;
      return HelperInviteLink(
        base: origin + at.group(1)!,
        id: int.parse(at.group(2)!),
        code: code,
      );
    }
    // The sign-in page the link led to, signed out: where it goes back to.
    final next = again ? null : _param(query, 'next');
    if (next == null ||
        !next.startsWith('/') ||
        next.startsWith('//') ||
        next.startsWith(r'/\')) {
      return null;
    }
    return _read(
      origin + rest.replaceFirst(RegExp(r'/+$'), '') + next,
      again: true,
    );
  }

  static String? _normal(String address) {
    final m = RegExp(
      r'^(https?)://([^/]+)(.*)$',
      caseSensitive: false,
    ).firstMatch(address.trim());
    if (m == null) return null;
    final scheme = m.group(1)!.toLowerCase();
    var host = m.group(2)!.toLowerCase();
    if (scheme == 'https' && host.endsWith(':443')) {
      host = host.substring(0, host.length - 4);
    }
    if (scheme == 'http' && host.endsWith(':80')) {
      host = host.substring(0, host.length - 3);
    }
    return '$scheme://$host${m.group(3)!.replaceFirst(RegExp(r'/+$'), '')}';
  }

  /// Whether an invite's [base] is one of this server's [addresses].
  static bool sameServer(String base, Iterable<String?> addresses) {
    final b = _normal(base);
    return b != null &&
        addresses.any((a) => a != null && _normal(a) == b);
  }

  /// Whether this invite is for one of [addresses].
  bool isFor(Iterable<String?> addresses) => sameServer(base, addresses);

  @override
  bool operator ==(Object other) =>
      other is HelperInviteLink &&
      other.base == base &&
      other.id == id &&
      other.code == code;

  @override
  int get hashCode => Object.hash(base, id, code);

  @override
  String toString() => '$base/connect/$id?invite=$code';
}

/// What's shown for the server's answer to an invite's check, as the web
/// console's inviteOutcome.
enum InviteOutcome {
  /// Its entry came back: on to the session.
  open,

  /// Used by someone else, run out, or not this help session's: This
  /// Invite Doesn't Work.
  gone,

  /// A server from before the check: update it.
  old,

  /// Anything else: the server's words (or why it couldn't be reached),
  /// with Try Again.
  error;

  static InviteOutcome of({int? status, bool missing = false}) =>
      switch (status) {
        200 => open,
        410 => gone,
        404 when missing => old,
        _ => error,
      };
}
