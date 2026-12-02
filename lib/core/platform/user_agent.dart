import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// What the app calls itself to a Periscope Server ("Periscope (Linux)"):
/// Account > Signed-In Devices names a sign-in by it, as it names a browser
/// by its own.
String get periscopeUserAgent {
  if (kIsWeb) return 'Periscope';
  final system = Platform.isAndroid
      ? 'Android'
      : Platform.isIOS
      ? 'iOS'
      : Platform.isWindows
      ? 'Windows'
      : Platform.isMacOS
      ? 'macOS'
      : Platform.isLinux
      ? 'Linux'
      : '';
  return system.isEmpty ? 'Periscope' : 'Periscope ($system)';
}

/// A client whose every request says it's the app ([periscopeUserAgent]).
class NamedClient extends http.BaseClient {
  NamedClient(this._inner);
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.putIfAbsent('User-Agent', () => periscopeUserAgent);
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}
