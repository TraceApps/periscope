import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../../core/settings/settings_store.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../hosts/model/host_os.dart';
import '../vault/vault.dart';

/// A computer on the Periscope Server, as it lists it.
@immutable
class ServerDevice {
  const ServerDevice({
    required this.id,
    required this.name,
    required this.owner,
    required this.group,
    required this.fingerprint,
    required this.online,
    required this.about,
    this.viewer,
    this.temporary = false,
  });

  factory ServerDevice.fromJson(Map<String, Object?> j) => ServerDevice(
    id: (j['id']! as num).toInt(),
    name: j['name']! as String,
    owner: j['owner'] as String? ?? '',
    group: j['group'] as String? ?? '',
    fingerprint: j['fingerprint'] as String? ?? '',
    online: j['online'] == true,
    viewer: j['viewer'] as String?,
    about: (j['about'] as Map?)?.cast<String, Object?>() ?? const {},
    temporary: j['temporary'] == true,
  );

  final int id;
  final String name;
  final String owner;
  final String group;

  /// Its agent's certificate: the computer answering must be this one.
  final String fingerprint;
  final bool online;

  /// Who's connected to it now.
  final String? viewer;

  /// What it said it is (the agent's About): system, desktop, graphics.
  final Map<String, Object?> about;

  /// A help session's computer, gone when they close it.
  final bool temporary;
}

/// A help link: for someone to run, to be helped (see
/// [PeriscopeServer.makeHelpLink]).
@immutable
class HelpLink {
  const HelpLink({required this.token, required this.url});
  final String token;
  final String url;
}

/// Something the server said no to, in words for a person.
class ServerException implements Exception {
  const ServerException(this.message, {this.twoStep = false});
  final String message;

  /// The password was right, and the account has two-step verification
  /// on: sign in again with the code from its authenticator app.
  final bool twoStep;

  @override
  String toString() => message;
}

/// The Periscope Server this device is signed in to, if any: its computers,
/// kept up to date while the app is in front, and the way to connect to
/// them from anywhere (the server takes a session's offer to the computer
/// and brings the answer back; see [connect]).
///
/// The address and the account's name live in the settings (this device's
/// only); the session token in the vault.
class PeriscopeServer extends ChangeNotifier with WidgetsBindingObserver {
  PeriscopeServer({
    required this.settings,
    required this.vault,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final SettingsStore settings;
  final Vault vault;
  final http.Client _client;

  static const String _tokenSecret = 'server.token';

  /// Server computers' host ids start with this: "server:12".
  static const String hostPrefix = 'server:';

  String? _token;

  /// The name an admin gave the server, if any.
  String? _name;
  List<ServerDevice> _devices = const <ServerDevice>[];
  String? _error;
  bool _loaded = false;
  Timer? _every;
  int _watchers = 0;
  bool _inFront = true;

  /// The server's address ("https://remote.example.com"), when signed in.
  String? get url => _token == null ? null : settings.serverUrl;
  bool get signedIn => url != null;

  /// Who this device is signed in as: their name, and username.
  String? get accountName => settings.serverAccountName;
  String? get username => settings.serverUsername;

  List<ServerDevice> get devices => _devices;

  /// Why the list couldn't be fetched last time, if it couldn't.
  String? get error => _error;
  bool get loaded => _loaded;

  /// The server's name for the list: the one an admin gave it ("Home
  /// Lab"), or its host ("remote.example.com").
  String get title => _name ?? Uri.tryParse(url ?? '')?.host ?? '';

  Future<void> load() async {
    _token = await vault.secret(_tokenSecret);
    WidgetsBinding.instance.addObserver(this);
    notifyListeners();
    if (signedIn) unawaited(refresh());
  }

  /// "remote.example.com" is https://remote.example.com; an address given
  /// with http:// (a server on the home network) stays as it is.
  static String normalize(String address) {
    var a = address.trim();
    while (a.endsWith('/')) {
      a = a.substring(0, a.length - 1);
    }
    if (!a.contains('://')) a = 'https://$a';
    return a;
  }

  Map<String, String> get _auth => <String, String>{
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  /// The server's sentence for a failed request, or a plain one.
  String _why(http.Response r) {
    try {
      final body = jsonDecode(r.body);
      if (body is Map && body['error'] is String) {
        return body['error'] as String;
      }
    } on FormatException {
      // Not JSON: say what happened in general.
    }
    return tr.serverAnswered(r.statusCode);
  }

  bool _asksTwoStep(http.Response r) {
    try {
      final body = jsonDecode(r.body);
      return body is Map && body['two_step'] == true;
    } on FormatException {
      return false;
    }
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw ServerException(tr.serverNoAnswer);
    } on Exception catch (e) {
      throw ServerException(tr.serverUnreachable('$e'));
    }
  }

  /// Signs in to the server at [address], with the authenticator app's
  /// [code] (or a recovery code) when the account has two-step
  /// verification on; throws [ServerException] with why not.
  Future<void> signIn(
    String address,
    String user,
    String password, {
    String? code,
  }) async {
    final base = normalize(address);
    final uri = Uri.tryParse('$base/api/login');
    if (uri == null || uri.host.isEmpty) {
      throw ServerException(tr.serverBadAddress);
    }
    final r = await _send(
      () => _client.post(
        uri,
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(<String, Object>{
          'username': user.trim(),
          'password': password,
          'app': true,
          if (code != null) 'code': code.trim(),
        }),
      ),
    );
    if (r.statusCode == 404) throw ServerException(tr.serverNotPeriscope);
    if (r.statusCode == 401 && _asksTwoStep(r)) {
      throw ServerException(_why(r), twoStep: true);
    }
    if (r.statusCode != 200) throw ServerException(_why(r));
    final Object? body;
    try {
      body = jsonDecode(r.body);
    } on FormatException {
      throw ServerException(tr.serverNotPeriscope);
    }
    final token = body is Map ? body['token'] : null;
    if (token is! String) throw ServerException(tr.serverNotPeriscope);
    _token = token;
    await vault.setSecret(_tokenSecret, token);
    await settings.setServerAccount(
      url: base,
      username: user.trim(),
      name: null,
    );
    // The account's own name, for Settings.
    final me = await _send(
      () => _client.get(Uri.parse('$base/api/me'), headers: _auth),
    );
    if (me.statusCode == 200) {
      final m = jsonDecode(me.body);
      if (m is Map && m['name'] is String) {
        await settings.setServerAccount(
          url: base,
          username: user.trim(),
          name: m['name'] as String,
        );
      }
    }
    _devices = const <ServerDevice>[];
    _loaded = false;
    notifyListeners();
    await refresh();
    _schedule();
  }

  /// Signs out, here and on the server.
  Future<void> signOut() async {
    final base = settings.serverUrl;
    final auth = _auth;
    _token = null;
    _name = null;
    _devices = const <ServerDevice>[];
    _error = null;
    _loaded = false;
    _schedule();
    await vault.setSecret(_tokenSecret, null);
    await settings.setServerAccount(url: null, username: null, name: null);
    notifyListeners();
    if (base != null && auth.isNotEmpty) {
      // Best effort: the token is gone from here either way.
      unawaited(
        _client
            .post(Uri.parse('$base/api/logout'), headers: auth)
            .timeout(const Duration(seconds: 10))
            .then((_) {}, onError: (_) {}),
      );
    }
  }

  /// The computers, fetched again.
  Future<void> refresh() async {
    final base = url;
    if (base == null) return;
    try {
      final r = await _send(
        () => _client.get(Uri.parse('$base/api/devices'), headers: _auth),
      );
      if (r.statusCode == 401) {
        // Signed out on the server (or the session ran out).
        _error = tr.serverSignedOut;
        _devices = const <ServerDevice>[];
      } else if (r.statusCode != 200) {
        _error = _why(r);
      } else {
        unawaited(_fetchName(base));
        final list = (jsonDecode(r.body) as Map)['devices'] as List;
        _devices = <ServerDevice>[
          for (final d in list)
            ServerDevice.fromJson((d as Map).cast<String, Object?>()),
        ];
        _error = null;
      }
    } on ServerException catch (e) {
      _error = e.message;
    } on Object {
      _error = tr.serverNotPeriscope;
    }
    _loaded = true;
    notifyListeners();
  }

  /// The server's name, from the check its sign-in page makes (nobody
  /// needs to be signed in for it).
  Future<void> _fetchName(String base) async {
    try {
      final r = await _client
          .get(Uri.parse('$base/api/setup'))
          .timeout(const Duration(seconds: 10));
      final body = jsonDecode(r.body);
      final name = body is Map ? body['name'] : null;
      final next = name is String && name.trim().isNotEmpty ? name : null;
      if (next != _name) {
        _name = next;
        notifyListeners();
      }
    } on Object {
      // Kept as it was: the host stands in.
    }
  }

  /// Takes a session's [offer] for computer [device] to the server, and
  /// brings back the computer's answer. [viewer] is what the computer shows
  /// beside the account's name ("Pixel 11 Pro Fold").
  Future<String> connect(int device, String offer, String viewer) async {
    final base = url;
    if (base == null) throw ServerException(tr.serverSignedOut);
    final r = await _send(
      () => _client.post(
        Uri.parse('$base/api/devices/$device/connect'),
        headers: <String, String>{
          ..._auth,
          'Content-Type': 'application/sdp',
          'X-Periscope-Viewer': viewer,
        },
        body: offer,
      ),
    );
    if (r.statusCode != 200) throw ServerException(_why(r));
    return r.body;
  }

  /// A help link, for someone who isn't on the server: they run the one
  /// command it shows, and their computer is listed until they close it.
  Future<HelpLink> makeHelpLink() async {
    final base = url;
    if (base == null) throw ServerException(tr.serverSignedOut);
    final r = await _send(
      () => _client.post(
        Uri.parse('$base/api/join-links'),
        headers: <String, String>{..._auth, 'Content-Type': 'application/json'},
        body: jsonEncode(<String, Object>{'help': true}),
      ),
    );
    if (r.statusCode != 200) throw ServerException(_why(r));
    final body = jsonDecode(r.body) as Map;
    return HelpLink(token: body['token'] as String, url: body['url'] as String);
  }

  /// The computer a help link brought, once it's up: its host, for
  /// connecting; null while they haven't run it yet.
  Future<Host?> helped(HelpLink link) async {
    final base = url;
    if (base == null) return null;
    final r = await _send(
      () => _client.get(
        Uri.parse('$base/api/join-links/${link.token}'),
        headers: _auth,
      ),
    );
    if (r.statusCode != 200) return null;
    final body = jsonDecode(r.body) as Map;
    if (body['online'] != true || body['device'] is! num) return null;
    await refresh();
    final id = '$hostPrefix${(body['device'] as num).toInt()}';
    for (final h in hosts) {
      if (h.id == id) return h;
    }
    return null;
  }

  /// The server's computer a host stands for, if it is one.
  ServerDevice? deviceFor(Host host) {
    final id = int.tryParse(host.id.substring(hostPrefix.length));
    if (!host.fromServer || id == null) return null;
    for (final d in _devices) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// The computers as hosts, for the list and for sessions: reached through
  /// the server, so their address is its.
  List<Host> get hosts {
    final server = Uri.tryParse(url ?? '');
    if (server == null) return const <Host>[];
    final port = server.hasPort
        ? server.port
        : (server.scheme == 'http' ? 80 : 443);
    return <Host>[
      for (final d in _devices)
        Host(
          id: '$hostPrefix${d.id}',
          label: d.name,
          address: server.host,
          protocol: Protocol.agent,
          port: port,
          os: d.about['name'] == null
              ? null
              : HostOs(
                  id: d.about['id'] as String? ?? 'linux',
                  name: d.about['name']! as String,
                  version: d.about['version'] as String?,
                  kernel: d.about['kernel'] as String?,
                  arch: d.about['arch'] as String?,
                  desktop: d.about['desktop'] as String?,
                  source: OsSource.agent,
                  checked: DateTime.now(),
                ),
          notes: switch ((d.temporary, d.viewer)) {
            (true, null) => tr.serverHelpSession,
            (true, final v?) =>
              '${tr.serverHelpSession} · ${tr.serverInUseBy(v)}',
            (false, final v?) => tr.serverInUseBy(v),
            (false, null) => null,
          },
        ),
    ];
  }

  /// Whether a server computer is on, as the server knows it.
  Reachability statusOf(Host host) => switch (deviceFor(host)) {
    null => Reachability.unknown,
    final d => d.online ? Reachability.reachable : Reachability.unreachable,
  };

  /// Keeps the list fresh while something shows it (and the app is in
  /// front); [unwatch] when it's gone.
  void watch() {
    _watchers++;
    _schedule();
    if (_watchers == 1 && signedIn) unawaited(refresh());
  }

  void unwatch() {
    _watchers = _watchers > 0 ? _watchers - 1 : 0;
    _schedule();
  }

  void _schedule() {
    final want = signedIn && _watchers > 0 && _inFront;
    if (want && _every == null) {
      _every = Timer.periodic(const Duration(seconds: 10), (_) => refresh());
    } else if (!want) {
      _every?.cancel();
      _every = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final front = state == AppLifecycleState.resumed;
    if (front == _inFront) return;
    _inFront = front;
    _schedule();
    if (front && signedIn && _watchers > 0) unawaited(refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _every?.cancel();
    _client.close();
    super.dispose();
  }
}
