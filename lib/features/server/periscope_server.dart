import 'dart:async';
import 'dart:convert';
import 'dart:io' show CertificateException, File, TlsException;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../../core/settings/settings_store.dart';
import '../../core/platform/user_agent.dart';
import '../../l10n/l10n.dart';
import '../power/restart_wait.dart' show restartWaiting;
import '../hosts/model/host.dart';
import '../hosts/model/host_os.dart';
import '../vault/vault.dart';
import 'helper_invite_link.dart';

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
    this.handedFrom,
    this.canWake = false,
    this.lan = const <String>[],
    this.macs = const <String>[],
    this.wakeVia,
    this.tags = const <String>[],
    this.mine = true,
    this.manage = true,
    this.sharedWith = 0,
    this.agent,
    this.agentVersion,
    this.runsAs,
    this.power = false,
    this.commands,
    this.boot,
    this.safeMode = false,
    this.safeBoot = false,
    this.restart,
    this.update,
    this.lastSeen,
    this.access = 'unattended',
    this.lastUsed,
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
    handedFrom: (j['handed_from'] as num?)?.toInt(),
    canWake: j['can_wake'] == true,
    access: j['access'] as String? ?? 'unattended',
    lastUsed: (j['last_used'] as num?)?.toInt(),
    lan: <String>[...?(j['lan'] as List?)?.whereType<String>()],
    macs: <String>[...?(j['macs'] as List?)?.whereType<String>()],
    wakeVia: j['wake_via'] as String?,
    tags: <String>[...?(j['tags'] as List?)?.whereType<String>()],
    mine: j['mine'] != false,
    manage: j['manage'] != false,
    sharedWith: (j['shared_with'] as num?)?.toInt() ?? 0,
    agent: j['agent'] as String?,
    agentVersion: j['agent_version'] as String?,
    runsAs: j['runs_as'] as String?,
    power: j['power'] == true,
    commands: j['commands'] as String?,
    boot: j['boot'] as String?,
    safeMode: j['safe_mode'] == true,
    safeBoot: j['safe_boot'] == true,
    restart: (j['restart'] as Map?)?.cast<String, Object?>(),
    update: (j['update'] as Map?)?.cast<String, Object?>(),
    lastSeen: switch (j['last_seen']) {
      final num t => DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000),
      _ => null,
    },
  );

  /// Run Command, for whoever may run one here (the server's word): "ok",
  /// "off" (Allow Run Command is off at the computer) or "update" (its agent
  /// is from before it); null where it isn't offered.
  final String? commands;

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

  /// Periscope Help joined by a hand-off: the help device it was handed
  /// over from (a session there offers Connect to it, and only there).
  final int? handedFrom;

  /// Offline, and the server knows an address to wake it by.
  final bool canWake;

  /// Its wired and Wi-Fi addresses and MACs, as its agent last said.
  final List<String> lan;
  final List<String> macs;

  /// The SSH host the signed-in person wakes it through (its Wake Through),
  /// by the id this app keeps for the host; null for the automatic choice.
  final String? wakeVia;

  /// Its tags, as set on its page.
  final List<String> tags;

  /// Whether it's the signed-in person's own, and whether they manage it
  /// (theirs, or any, for an admin); one they don't manage was shared.
  final bool mine;
  final bool manage;

  /// How many people its owner shared it with.
  final int sharedWith;

  /// How it's reached: unattended (connects right away) or ask (its
  /// person says yes each time).
  final String access;

  /// When this person last connected to it, from any app or browser (Unix
  /// seconds; the server's activity log, 90 days of it).
  final int? lastUsed;

  /// Its files can be opened from here, as its page offers them: on,
  /// unattended, an agent that serves files, and not a help session's.
  bool get files =>
      online && about['files'] == true && access == 'unattended' && !temporary;

  /// Its agent against the server's build: current, behind or unknown.
  final String? agent;
  final String? agentVersion;

  /// How its agent runs: "service", "person" (as whoever is signed in
  /// there) or "help"; null from an agent before it said.
  final String? runsAs;

  /// Its agent takes Power (Sleep, Restart, Shut Down); false from one too
  /// old to know the request.
  final bool power;

  /// Which start of the computer its agent last said it was on: Restart
  /// and Reconnect knows a new start by it.
  final String? boot;

  /// Online, and started in Safe Mode (Windows): sessions say so, and
  /// Power offers Restart Normally.
  final bool safeMode;

  /// Its agent takes Restart in Safe Mode (Windows, as the service).
  final bool safeBoot;

  /// Restarted through Power, until it's back: {phase, elapsed, safe, by}
  /// as the server words it (restart.rs; restart_wait.dart).
  final Map<String, Object?>? restart;

  /// Where an update of its agent has got to, as the agent said it
  /// ({state, percent, detail}); only while it's behind.
  final Map<String, Object?>? update;

  /// When the server last heard from it.
  final DateTime? lastSeen;
}

/// A help link: for someone to run, to be helped (see
/// [PeriscopeServer.makeHelpLink]).
@immutable
class HelpLink {
  const HelpLink({
    required this.token,
    required this.url,
    this.code,
    this.codePage,
    this.command,
    this.qr,
    this.expires,
  });
  final String token;
  final String url;

  /// Until when it works (seconds since 1970); null from a server from
  /// before.
  final int? expires;

  /// The link as a QR code (SVG), for a phone's camera to open; null from
  /// a server from before.
  final String? qr;

  /// The nine digits to read out, and the page they're typed at (the
  /// server's /help); null from a server too old to make one.
  final String? code;
  final String? codePage;

  /// What the link's page has them run, for someone who'd rather paste it.
  final String? command;
}

/// A single sign-on provider an admin set up on the server.
@immutable
class SsoProvider {
  const SsoProvider(this.id, this.name, [this.logo]);
  final int id;
  final String name;

  /// Which bundled logo (`assets/sso/NAME.svg`) the server recognized.
  final String? logo;
}

/// An invite or reset link, taken apart: the server it's for, its token, and
/// (once the server was asked) what it says.
@immutable
class InviteLink {
  const InviteLink(
    this.base,
    this.token, [
    this.info = const <String, Object?>{},
  ]);
  final String base;
  final String token;
  final Map<String, Object?> info;

  /// "invite" or "reset", once the server has said.
  String get kind => (info['kind'] as String?) ?? 'invite';
  bool get usable => info['usable'] == true;
  bool get used => info['used'] == true;
  String get by => (info['by'] as String?) ?? '';
  String get person => (info['person'] as String?) ?? '';

  /// The role an invite makes ("admin" or "member").
  String get role => (info['role'] as String?) ?? 'member';

  /// When the link stops working (Unix seconds), if the server said.
  int? get expires => (info['expires'] as num?)?.toInt();

  InviteLink withInfo(Map<String, Object?> info) =>
      InviteLink(base, token, info);

  /// `https://server/invite/TOKEN` or `https://server/reset/TOKEN`, as
  /// pasted (extra text around it is fine).
  static InviteLink? parse(String text) {
    final m = RegExp(r'(https?://[^\s/]+)/(?:invite|reset)/([A-Za-z0-9_\-]+)')
        .firstMatch(text);
    if (m == null) return null;
    return InviteLink(m.group(1)!, m.group(2)!);
  }
}

/// One kept version of a person's synced connections.
@immutable
class SyncVersion {
  const SyncVersion(this.version, this.at, this.device, this.size);
  final int version;
  final DateTime at;
  final String device;
  final int size;

  factory SyncVersion.fromJson(Map<String, Object?> j) => SyncVersion(
    (j['version'] as num).toInt(),
    DateTime.fromMillisecondsSinceEpoch(
      ((j['at'] as num?) ?? 0).toInt() * 1000,
    ),
    (j['device'] as String?) ?? '',
    ((j['size'] as num?) ?? 0).toInt(),
  );
}

/// What the server keeps of a person's synced connections.
@immutable
class SyncStatus {
  const SyncStatus(
    this.versions,
    this.maxBytes, {
    this.epoch,
    this.mark,
    this.rekeyed,
  });
  final List<SyncVersion> versions;
  final int maxBytes;

  /// Which copy of the server's data this is: a restore from a backup makes a
  /// new one (null from a server before it).
  final String? epoch;

  /// Changes with each Delete from the Server ('' when there was none; null
  /// from a server before it).
  final String? mark;

  /// When and on which device the sync passphrase was last changed.
  final SyncVersion? rekeyed;

  SyncVersion? get latest => versions.isEmpty ? null : versions.first;

  factory SyncStatus.fromJson(Map<String, Object?> j) => SyncStatus(
    <SyncVersion>[
      for (final v in (j['versions'] as List?) ?? const <Object?>[])
        if (v is Map) SyncVersion.fromJson(v.cast<String, Object?>()),
    ],
    ((j['max_bytes'] as num?) ?? 0).toInt(),
    epoch: j['epoch'] as String?,
    mark: j['mark'] as String?,
    rekeyed: j['rekeyed'] is Map
        ? SyncVersion.fromJson((j['rekeyed'] as Map).cast<String, Object?>())
        : null,
  );
}

/// A push made from an out-of-date copy: what the server has now.
class SyncConflict implements Exception {
  const SyncConflict(this.status);
  final SyncStatus status;
}

/// A push refused because the synced copy was deleted from the server (Delete
/// from the Server on another device) since this device last synced.
class SyncDeletedElsewhere implements Exception {
  const SyncDeletedElsewhere();
}

/// What the sign-in page of a server offers.
@immutable
class SignInOptions {
  const SignInOptions({
    required this.providers,
    required this.passwordLogin,
    required this.canReset,
  });
  final List<SsoProvider> providers;
  final bool passwordLogin;
  final bool canReset;
}

/// How hard a password is to guess, as a server judges it (zxcvbn's 0 to
/// 4), what would make it better, and whether the server asks for [strong]
/// or better ([required]).
class PasswordStrength {
  const PasswordStrength({
    required this.score,
    required this.warning,
    required this.suggestions,
    required this.required,
    required this.strong,
    this.serverOk,
  });
  final int score;
  final String warning;
  final List<String> suggestions;
  final bool required;
  final int strong;

  /// The server's own check (its length rule and policy, as setting the
  /// password checks), from a server that says it.
  final bool? serverOk;

  /// The server would take it.
  bool get ok => serverOk ?? (!required || score >= strong);
}

/// Something the server said no to, in words for a person.
class ServerException implements Exception {
  const ServerException(
    this.message, {
    this.twoStep = false,
    this.data,
    this.missing = false,
    this.status,
  });
  final String message;

  /// The HTTP status the server answered with, where it was asked for (a
  /// locked backup's 428: ask for its passphrase).
  final int? status;

  /// The server has no such page at all (its own "Not found", not an
  /// answer about one thing): a server from before the page was added.
  final bool missing;

  /// The rest of the server's answer, where it said more than why (a
  /// wake's `log`, its lines for the waking dialog's Details).
  final Map<String, Object?>? data;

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
  }) : _client = NamedClient(client ?? http.Client());

  final SettingsStore settings;
  final Vault vault;
  final http.Client _client;

  static const String _tokenSecret = 'server.token';

  /// Server computers' host ids start with this: "server:12".
  static const String hostPrefix = 'server:';

  String? _token;

  /// The account's role on the server ("admin", "member"...).
  String? _role;

  /// The name an admin gave the server, if any.
  String? _name;
  List<ServerDevice> _devices = const <ServerDevice>[];

  /// The server's public address services, as its list of computers last
  /// named them; see [stun].
  List<String>? _stun;

  /// Help sessions this account was invited to (Invite a Helper), by
  /// computer id: not on its list, as they aren't its, but kept beside it
  /// (so [deviceFor] finds them) with the invite's code, which [connect]
  /// sends with the offer.
  final Map<int, ({ServerDevice device, String code})> _invited =
      <int, ({ServerDevice device, String code})>{};

  /// A helper invite opened while signed out: opened once signed in
  /// ([takePendingInvite]), as the web console keeps it through sign-in.
  HelperInviteLink? pendingInvite;

  /// [pendingInvite], once: null when there's none, or it's for another
  /// server than the one signed in to.
  HelperInviteLink? takePendingInvite() {
    final link = pendingInvite;
    pendingInvite = null;
    if (link == null || !link.isFor(addresses)) return null;
    return link;
  }

  /// Every address this server is known by here: the one in use, and its
  /// home and remote ones.
  List<String?> get addresses => <String?>[
    url,
    settings.serverHomeUrl,
    settings.serverRemoteUrl,
  ];

  String? _error;
  bool _loaded = false;
  Timer? _every;
  int _watchers = 0;
  bool _inFront = true;

  /// The server's address ("https://remote.example.com"), when signed in.
  String? get url => _token == null ? null : settings.serverUrl;
  bool get signedIn => url != null;

  /// Whether the server has a home and a remote address, so which one is in
  /// use is worth saying.
  bool get hasBothAddresses => signedIn && settings.serverHasBothAddresses;

  /// Whether the home address is the one in use (on the home network).
  bool get onHome => hasBothAddresses && url == settings.serverHomeUrl;

  bool _signedOut = false;

  /// The server says this device's session is over (signed out there, or it
  /// ran out): signing in again, from here, is what's needed.
  bool get needsSignIn => signedIn && _signedOut;

  DateTime? _resolvedAt;
  bool _resolving = false;

  /// Points the app at the home address when the server answers there, and
  /// at the remote one when it doesn't, by reachability alone (never the
  /// kind of network), so it moves by itself as someone walks in or out. A
  /// no-op unless both addresses are set; checked at most every 15 seconds
  /// unless [force]d.
  Future<void> resolveAddress({bool force = false}) async {
    final home = settings.serverHomeUrl;
    final remote = settings.serverRemoteUrl;
    if (!signedIn || home == null || remote == null || _resolving) return;
    final at = _resolvedAt;
    if (!force && at != null && DateTime.now().difference(at).inSeconds < 15) {
      return;
    }
    _resolving = true;
    try {
      var homeAnswers = false;
      try {
        final r = await _client
            .get(Uri.parse('$home/api/setup'))
            .timeout(const Duration(seconds: 2));
        final body = r.statusCode == 200 ? jsonDecode(r.body) : null;
        homeAnswers = body is Map && body.containsKey('needed');
      } on Object {
        homeAnswers = false;
      }
      _resolvedAt = DateTime.now();
      final want = homeAnswers ? home : remote;
      if (want != settings.serverUrl) {
        await settings.setServerActiveUrl(want);
        notifyListeners();
      }
    } finally {
      _resolving = false;
    }
  }

  /// Saves the server's [home] and [remote] addresses (given as typed) and
  /// moves to the one that answers.
  Future<void> setAddresses({String? home, String? remote}) async {
    String? clean(String? a) =>
        a == null || a.trim().isEmpty ? null : normalize(a);
    await settings.setServerAddresses(home: clean(home), remote: clean(remote));
    await resolveAddress(force: true);
    notifyListeners();
    unawaited(refresh());
  }

  String? get role => _role;

  /// Who this device is signed in as, by id, and when their photo was set
  /// (from /api/me); null before it's known, or without a photo.
  int? get accountId => _accountId;
  int? get accountPicture => _accountPicture;
  int? _accountId;
  int? _accountPicture;

  void _readMe(Map<Object?, Object?> m) {
    _accountId = (m['id'] as num?)?.toInt();
    _accountPicture = (m['picture'] as num?)?.toInt();
  }

  /// Someone's photo on the server ([at]: when it was set, so a new one
  /// isn't the old one from a cache), and how to ask for it.
  Uri? personPictureUri(int id, int at) {
    final base = url;
    return base == null
        ? null
        : Uri.parse('$base/api/people/$id/picture?t=$at');
  }

  Map<String, String> get pictureHeaders => _auth;

  /// Your own photo (a small square, made by [squarePhoto]): kept by the
  /// server, beside your name everywhere.
  Future<void> setMyPicture(Uint8List png) async {
    final base = url;
    if (base == null) throw ServerException(tr.serverSignedOut);
    final r = await _send(
      () => _client.put(
        Uri.parse('$base/api/me/picture'),
        headers: <String, String>{..._auth, 'Content-Type': 'image/png'},
        body: png,
      ),
    );
    if (r.statusCode != 200) throw ServerException(_why(r));
    _accountPicture = ((jsonDecode(r.body) as Map)['picture'] as num?)?.toInt();
    notifyListeners();
  }

  /// Back to your initial.
  Future<void> removeMyPicture() async {
    await api('DELETE', '/me/picture');
    _accountPicture = null;
    notifyListeners();
  }

  /// Who this device is signed in as: their name, and username.
  String? get accountName => settings.serverAccountName;
  String? get username => settings.serverUsername;

  List<ServerDevice> get devices => _devices;

  /// The public address services (STUN) a session through this server asks,
  /// as the server names them with its list of computers: its own
  /// (PERISCOPE_STUN), and none when it has them off or relays every
  /// connection. The session asks exactly these, as the agent and the
  /// browser viewer do. Null when the server named none (one from before it
  /// did): the session then asks the built-in ones, as it always has.
  List<String>? get stun => _stun;

  /// [stun] as a list of computers ([body], decoded) names it.
  @visibleForTesting
  static List<String>? stunFrom(Object? body) {
    final named = body is Map ? body['stun'] : null;
    if (named is! List) return null;
    return <String>[
      for (final s in named)
        if (s is String && s.trim().isNotEmpty) s.trim(),
    ];
  }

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
    if (signedIn) {
      // Not waited for: a home address that doesn't answer costs two seconds.
      unawaited(resolveAddress(force: true).whenComplete(refresh));
    }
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
    // Its own "no such page" (exactly what the server's web interface says
    // for a path it doesn't have): a server from before this was added. A
    // proxy's own 404 page says what it says.
    if (r.statusCode == 404 && r.body.trim() == 'Not found') {
      return tr.serverTooOld;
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

  Future<http.Response> _send(
    Future<http.Response> Function() request, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    try {
      return await request().timeout(timeout);
    } on TimeoutException {
      throw ServerException(tr.serverNoAnswer);
    } on TlsException catch (e) {
      throw ServerException(tlsProblem(e));
    } on Exception catch (e) {
      throw ServerException(tr.serverUnreachable('$e'));
    }
  }

  /// A failed HTTPS handshake in words, with what to do: a certificate this
  /// device doesn't trust (self-signed, expired, for another name), or a
  /// server that doesn't speak HTTPS at all.
  @visibleForTesting
  static String tlsProblem(TlsException e) {
    final what = '${e.message} ${e.osError?.message ?? ''}'.toUpperCase();
    if (what.contains('CERTIFICATE') || e is CertificateException) {
      return tr.serverCertUntrusted;
    }
    return tr.serverNotHttps;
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
    await _adopt(base, token, user.trim());
  }

  /// Signs in with a session token the server issued after a single
  /// sign-on (see [SsoFlow]); the account's username is the server's.
  Future<void> signInWithToken(String address, String token) async {
    final base = normalize(address);
    await _adopt(base, token, null);
  }

  /// Keeps [token] as this device's session on [base] and loads the account
  /// and its computers. [username] is what the person typed, if they did.
  Future<void> _adopt(String base, String token, String? username) async {
    _token = token;
    _signedOut = false;
    await vault.setSecret(_tokenSecret, token);
    await settings.setServerAccount(
      url: base,
      username: username ?? '',
      name: null,
    );
    // The account's own name and username, for Settings.
    final me = await _send(
      () => _client.get(Uri.parse('$base/api/me'), headers: _auth),
    );
    if (me.statusCode != 200) {
      _token = null;
      await vault.setSecret(_tokenSecret, null);
      await settings.setServerAccount(url: null, username: null, name: null);
      throw ServerException(_why(me));
    }
    final m = jsonDecode(me.body);
    if (m is Map) {
      await settings.setServerAccount(
        url: base,
        username: m['username'] as String? ?? username ?? '',
        name: m['name'] as String?,
      );
      _role = m['role'] as String?;
      _readMe(m);
    }
    _devices = const <ServerDevice>[];
    _stun = null;
    _invited.clear();
    _loaded = false;
    notifyListeners();
    await refresh();
    _schedule();
  }

  /// How people can sign in at [address]: its single sign-on providers,
  /// whether the password form applies, and whether "Forgot password?"
  /// can send a link. Null when it can't be asked (not a server, or not
  /// reachable); the password form then shows as it always did.
  Future<SignInOptions?> signInOptions(String address) async {
    final uri = Uri.tryParse('${normalize(address)}/api/auth/providers');
    if (uri == null || uri.host.isEmpty) return null;
    try {
      final r = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final body = jsonDecode(r.body);
      if (body is! Map) return null;
      return SignInOptions(
        providers: <SsoProvider>[
          for (final p in (body['providers'] as List? ?? const <Object?>[]))
            if (p is Map && p['id'] is num && p['name'] is String)
              SsoProvider(
                (p['id'] as num).toInt(),
                p['name'] as String,
                p['logo'] as String?,
              ),
        ],
        passwordLogin: body['password_login'] != false,
        canReset: body['can_reset'] == true,
      );
    } on Object {
      return null;
    }
  }

  /// A one-time permission to add a sign-in method to this account through
  /// the browser (see [SsoFlow.link]).
  Future<String> ssoLinkTicket() async {
    final body = await api('POST', '/me/sso/link-ticket') as Map;
    return body['ticket'] as String;
  }

  /// Asks the server at [address] to email a reset link to [who] (a
  /// username or email address). It answers the same whoever that is.
  Future<String> forgotPassword(String address, String who) async {
    final r = await _send(
      () => _client.post(
        Uri.parse('${normalize(address)}/api/forgot'),
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(<String, String>{'who': who.trim()}),
      ),
    );
    if (r.statusCode != 200) throw ServerException(_why(r));
    final body = jsonDecode(r.body);
    return body is Map && body['message'] is String
        ? body['message'] as String
        : tr.serverResetSent;
  }

  /// How hard [password] is to guess, as the server at [address] judges it
  /// for its Strong policy (the meter under a new password): null when it
  /// can't say (unreachable, or a server from before it could).
  ///
  /// [token]: a reset link's, so the server counts its person's name and
  /// username. [asMe]: signed in to this server, changing one's own, so it
  /// counts one's name and username as it has them now.
  Future<PasswordStrength?> passwordStrength(
    String address,
    String password, {
    List<String> mine = const <String>[],
    String? token,
    bool asMe = false,
  }) async {
    final uri = Uri.tryParse('${normalize(address)}/api/password-strength');
    if (uri == null || uri.host.isEmpty) return null;
    try {
      final r = await _client
          .post(
            uri,
            headers: <String, String>{
              'Content-Type': 'application/json',
              if (asMe && _token != null) 'Authorization': 'Bearer $_token',
            },
            body: jsonEncode(<String, Object>{
              'password': password,
              'mine': mine,
              'token': ?token,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final body = jsonDecode(r.body);
      if (body is! Map || body['score'] is! num) return null;
      return PasswordStrength(
        score: (body['score'] as num).toInt(),
        warning: body['warning'] as String? ?? '',
        suggestions: <String>[
          for (final s in (body['suggestions'] as List? ?? const <Object?>[]))
            if (s is String) s,
        ],
        required: body['required'] == true,
        strong: (body['strong'] as num?)?.toInt() ?? 3,
        serverOk: body['ok'] as bool?,
      );
    } on Object {
      return null;
    }
  }

  /// Whether the server at [address] holds out for strong passwords (its
  /// setup answer says, for the pages that set one); null when it can't be
  /// asked.
  Future<bool?> strongPasswords(String address) async {
    final uri = Uri.tryParse('${normalize(address)}/api/setup');
    if (uri == null || uri.host.isEmpty) return null;
    try {
      final r = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final body = jsonDecode(r.body);
      return body is Map ? body['strong_passwords'] as bool? : null;
    } on Object {
      return null;
    }
  }

  /// Whether the server at [address] is new and still needs its first
  /// account (set up with the code in its log). False when it can't be
  /// asked.
  Future<bool> setupNeeded(String address) async =>
      (await setupInfo(address))?.needed ?? false;

  /// What a server says of itself before anyone signs in: whether it's new
  /// (no account yet), and its name, where an admin has given it one (the
  /// web console's sign-in shows it). Null if it doesn't answer.
  Future<({bool needed, String? name})?> setupInfo(String address) async {
    final uri = Uri.tryParse('${normalize(address)}/api/setup');
    if (uri == null || uri.host.isEmpty) return null;
    try {
      final r = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final body = jsonDecode(r.body);
      if (body is! Map) return null;
      final name = body['name'];
      return (
        needed: body['needed'] == true,
        name: name is String && name.trim().isNotEmpty ? name.trim() : null,
      );
    } on Object {
      return null;
    }
  }

  /// Makes the first account on a new server (an admin) and signs in.
  Future<void> setUp(
    String address, {
    required String code,
    required String name,
    required String username,
    required String password,
  }) async {
    final base = normalize(address);
    final r = await _send(
      () => _client.post(
        Uri.parse('$base/api/setup'),
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(<String, Object>{
          'code': code.trim(),
          'name': name.trim(),
          'username': username.trim(),
          'password': password,
          'app': true,
        }),
      ),
    );
    if (r.statusCode == 404) throw ServerException(tr.serverNotPeriscope);
    await _adoptFrom(r, base, username.trim());
  }

  /// Starts a new server at [address] from a backup instead of a first
  /// account (a server being moved or rebuilt), as the web's setup page:
  /// [code] is the setup code in its log, [passphrase] opens a locked
  /// backup. The server then restarts on it ([answersAgain]). A locked
  /// backup without its passphrase, or with a wrong one, is refused with
  /// status 428; a wrong code with 403.
  Future<void> setupRestore(
    String address, {
    required String code,
    required Uint8List backup,
    String? passphrase,
  }) async {
    final base = normalize(address);
    final r = await _send(() async {
      final request = http.Request('PUT', Uri.parse('$base/api/setup/restore'))
        // Its own connection: one the server refused before reading the
        // file (a wrong code) is closed, and reused it breaks the next.
        ..persistentConnection = false
        ..headers.addAll(<String, String>{
          'Content-Type': 'application/octet-stream',
          'x-setup-code': code.trim(),
          if (passphrase != null)
            'x-backup-passphrase': base64Encode(utf8.encode(passphrase)),
        })
        ..bodyBytes = backup;
      return http.Response.fromStream(await _client.send(request));
    }, timeout: Duration(minutes: 2 + backup.length ~/ (1 << 20)));
    if (r.statusCode == 404) throw ServerException(tr.serverNotPeriscope);
    if (r.statusCode < 200 || r.statusCode > 299) {
      throw ServerException(_why(r), status: r.statusCode);
    }
  }

  /// After a restore the server at [address] restarts: true once it
  /// answers again, false when it hasn't after about a minute and a half.
  Future<bool> answersAgain(String address) async {
    final uri = Uri.parse('${normalize(address)}/api/setup');
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    for (var i = 0; i < 90; i++) {
      try {
        final r = await _client.get(uri).timeout(const Duration(seconds: 5));
        if (r.statusCode == 200) return true;
      } on Object {
        // Still restarting.
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    return false;
  }

  /// What an invite or reset link says: [InviteLink.kind] is "invite" (a
  /// new account) or "reset" (a new password).
  Future<InviteLink> inviteInfo(String link) async {
    final parsed = InviteLink.parse(link);
    if (parsed == null) throw ServerException(tr.serverLinkBad);
    final r = await _send(
      () => _client.get(Uri.parse('${parsed.base}/api/invite/${parsed.token}')),
    );
    if (r.statusCode == 404) throw ServerException(tr.serverLinkBad);
    if (r.statusCode != 200) throw ServerException(_why(r));
    final body = jsonDecode(r.body);
    if (body is! Map) throw ServerException(tr.serverNotPeriscope);
    return parsed.withInfo(body.cast<String, Object?>());
  }

  /// Uses [link]: makes the account ([name], [username]) or sets the new
  /// password, and signs in.
  Future<void> acceptInvite(
    InviteLink link, {
    String name = '',
    String username = '',
    required String password,
  }) async {
    final r = await _send(
      () => _client.post(
        Uri.parse('${link.base}/api/invite/${link.token}'),
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(<String, Object>{
          if (link.kind == 'invite') 'name': name.trim(),
          if (link.kind == 'invite') 'username': username.trim(),
          'password': password,
          'app': true,
        }),
      ),
    );
    await _adoptFrom(
      r,
      link.base,
      link.kind == 'invite' ? username.trim() : null,
    );
  }

  /// Signs in from a response that carries the session [token].
  Future<void> _adoptFrom(
    http.Response r,
    String base,
    String? username,
  ) async {
    if (r.statusCode != 200) throw ServerException(_why(r));
    final Object? body;
    try {
      body = jsonDecode(r.body);
    } on FormatException {
      throw ServerException(tr.serverNotPeriscope);
    }
    final token = body is Map ? body['token'] : null;
    // A reset with two-step verification on: the password is set, and the
    // server wants it signed in with, code and all.
    if (body is Map && body['sign_in'] == true) {
      throw ServerException(
        tr.serverLinkResetSignIn,
        data: const <String, Object?>{'sign_in': true},
      );
    }
    if (token is! String) throw ServerException(tr.serverNotPeriscope);
    await _adopt(base, token, username);
  }

  /// Signs out, here and on the server.
  Future<void> signOut() async {
    final base = settings.serverUrl;
    final auth = _auth;
    _token = null;
    _name = null;
    _role = null;
    _accountId = null;
    _accountPicture = null;
    _devices = const <ServerDevice>[];
    _stun = null;
    _invited.clear();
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
    await resolveAddress();
    final base = url;
    if (base == null) return;
    try {
      final r = await _send(
        () => _client.get(Uri.parse('$base/api/devices'), headers: _auth),
      );
      if (r.statusCode == 401) {
        // Signed out on the server (or the session ran out).
        _signedOut = true;
        _error = tr.serverSignedOutAt(base);
        _devices = const <ServerDevice>[];
      } else if (r.statusCode != 200) {
        _error = _why(r);
      } else {
        unawaited(_fetchName(base));
        unawaited(_fetchRole(base));
        final body = jsonDecode(r.body) as Map;
        final list = body['devices'] as List;
        _devices = <ServerDevice>[
          for (final d in list)
            ServerDevice.fromJson((d as Map).cast<String, Object?>()),
        ];
        _stun = stunFrom(body);
        _error = null;
        _signedOut = false;
        if (_invited.isNotEmpty) unawaited(_refreshInvited(base));
        _settleUpdating();
        _schedule();
      }
    } on ServerException catch (e) {
      _error = e.message;
    } on Object {
      _error = tr.serverNotPeriscope;
    }
    _loaded = true;
    notifyListeners();
  }

  /// The help sessions this account was invited to, fetched again with the
  /// list (online, who's on it); forgotten once over (the invite's gone
  /// with its help session).
  Future<void> _refreshInvited(String base) async {
    for (final MapEntry(key: id, value: kept) in _invited.entries.toList()) {
      try {
        final r = await _client
            .get(
              Uri.parse('$base/api/devices/$id/invited').replace(
                queryParameters: <String, String>{'invite': kept.code},
              ),
              headers: _auth,
            )
            .timeout(const Duration(seconds: 10));
        if (_invited[id] != kept) continue;
        if (r.statusCode == 410 || r.statusCode == 404) {
          _invited.remove(id);
        } else if (r.statusCode == 200) {
          final body = jsonDecode(r.body);
          if (body is Map) {
            _invited[id] = (
              device: ServerDevice.fromJson(body.cast<String, Object?>()),
              code: kept.code,
            );
          }
        }
      } on Object {
        // Kept as it was.
      }
    }
    notifyListeners();
  }

  /// The account's role, which decides what the app offers to manage.
  Future<void> _fetchRole(String base) async {
    try {
      final r = await _client
          .get(Uri.parse('$base/api/me'), headers: _auth)
          .timeout(const Duration(seconds: 10));
      final body = jsonDecode(r.body);
      final role = r.statusCode == 200 && body is Map
          ? body['role'] as String?
          : null;
      final picture = _accountPicture;
      if (r.statusCode == 200 && body is Map) _readMe(body);
      if (role != _role || picture != _accountPicture) {
        _role = role;
        notifyListeners();
      }
    } on Object {
      // Kept as it was.
    }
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
  /// beside the account's name ("Pixel 9 Pro Fold").
  Future<String> connect(int device, String offer, String viewer) async {
    final base = url;
    if (base == null) throw ServerException(tr.serverSignedOut);
    // A help session this account was invited to: the invite goes with
    // the offer, which claims it (the person there is asked first).
    final invite = _invited[device]?.code;
    final r = await _send(
      () => _client.post(
        Uri.parse('$base/api/devices/$device/connect').replace(
          queryParameters: invite == null
              ? null
              : <String, String>{'invite': invite},
        ),
        headers: <String, String>{
          ..._auth,
          'Content-Type': 'application/sdp',
          'X-Periscope-Viewer': viewer,
        },
        body: offer,
      ),
    );
    if (r.statusCode != 200) throw ServerException(_why(r));
    // Recorded on the server (Record Sessions): "on", or "older" when it
    // should be and the computer's agent can't (said only to whoever
    // manages it).
    final recorded = r.headers['x-periscope-recording'];
    if (recorded == null) {
      _recorded.remove(device);
    } else {
      _recorded[device] = recorded;
    }
    return r.body;
  }

  final Map<int, String> _recorded = <int, String>{};

  /// What the server said of recording the last session it carried to
  /// computer [device]: "on", "older", or null (not recorded).
  String? recordedFor(int device) => _recorded[device];

  /// The recordings this account may see (Recordings), a page at a time,
  /// newest first, with what they can be filtered by.
  Future<Map<String, Object?>> recordings({int? before, int? device, String? person}) async {
    final body = await api(
      'GET',
      '/recordings',
      query: <String, String>{
        'before': ?before?.toString(),
        'device': ?device?.toString(),
        'person': ?person,
      },
    );
    return (body! as Map).cast<String, Object?>();
  }

  /// One recording, as the list gives it, with whether this account may
  /// delete it.
  Future<Map<String, Object?>> recording(int id) async {
    final body = await api('GET', '/recordings/$id');
    return (body! as Map).cast<String, Object?>();
  }

  /// A link that plays recording [id] for a while without signing in (the
  /// device's own player opens it), as a full address.
  Future<String> recordingLink(int id) async {
    final body = await api('POST', '/recordings/$id/play') as Map;
    return '$url${body['url']}';
  }

  /// Deletes recording [id] (an admin).
  Future<void> deleteRecording(int id) => api('DELETE', '/recordings/$id');

  /// Saves recording [id] into [to], saying how far it's got (bytes, and
  /// of how many) as it comes; stops (and removes what came) once
  /// [canceled] says so, throwing [RecordingCanceled].
  Future<void> downloadRecording(
    int id,
    File to, {
    void Function(int got, int total)? progress,
    bool Function()? canceled,
  }) async {
    final base = url;
    if (base == null) throw ServerException(tr.serverSignedOut);
    final http.StreamedResponse r;
    try {
      r = await _client
          .send(http.Request('GET', Uri.parse('$base/api/recordings/$id/video?download=1'))..headers.addAll(_auth))
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw ServerException(tr.serverNoAnswer);
    } on Exception catch (e) {
      throw ServerException(tr.serverUnreachable('$e'));
    }
    if (r.statusCode != 200) {
      throw ServerException(_why(await http.Response.fromStream(r)), status: r.statusCode);
    }
    final total = r.contentLength ?? 0;
    final sink = to.openWrite();
    var got = 0;
    try {
      await for (final chunk in r.stream) {
        if (canceled?.call() ?? false) throw const RecordingCanceled();
        sink.add(chunk);
        got += chunk.length;
        progress?.call(got, total);
      }
      await sink.flush();
      await sink.close();
    } on Object {
      await sink.close();
      if (to.existsSync()) await to.delete();
      rethrow;
    }
  }

  /// Calls the server's API as this account: [method] [path] (under /api),
  /// with [body] as JSON and [query] parameters. Returns the decoded JSON
  /// (null for an empty answer); throws [ServerException] with the server's
  /// own sentence when it says no. A 401 means the session ended, so the
  /// device is signed out as the list would be.
  Future<Object?> api(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
  }) async {
    final base = url;
    if (base == null) throw ServerException(tr.serverSignedOut);
    var uri = Uri.parse('$base/api$path');
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: query);
    }
    final headers = <String, String>{
      ..._auth,
      if (body != null) 'Content-Type': 'application/json',
    };
    final r = await _send(() async {
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      return http.Response.fromStream(await _client.send(request));
    });
    if (r.statusCode == 401 && !_asksTwoStep(r)) {
      _signedOut = true;
      _error = tr.serverSignedOutAt(base);
      _devices = const <ServerDevice>[];
      notifyListeners();
    }
    if (r.statusCode < 200 || r.statusCode > 299) {
      throw ServerException(
        _why(r),
        data: _body(r),
        missing: r.statusCode == 404 && r.body.trim() == 'Not found',
        status: r.statusCode,
      );
    }
    if (r.body.isEmpty) return null;
    try {
      return jsonDecode(r.body);
    } on FormatException {
      return null;
    }
  }

  /// An answer's JSON object, if it is one.
  Map<String, Object?>? _body(http.Response r) {
    try {
      final body = jsonDecode(r.body);
      return body is Map ? body.cast<String, Object?>() : null;
    } on FormatException {
      return null;
    }
  }

  /// Sends [bytes] as the whole body (a backup to restore): [method] [path]
  /// under /api. Returns the decoded JSON answer, as [api] does.
  Future<Object?> apiFile(
    String method,
    String path,
    Uint8List bytes, {
    Map<String, String>? headers,
  }) async {
    final base = url;
    if (base == null) throw ServerException(tr.serverSignedOut);
    final r = await _send(() async {
      final request = http.Request(method, Uri.parse('$base/api$path'))
        // Its own connection: one the server refused before reading the
        // file is closed, and reused it breaks the next ask.
        ..persistentConnection = false
        ..headers.addAll(<String, String>{
          ..._auth,
          'Content-Type': 'application/octet-stream',
          ...?headers,
        })
        ..bodyBytes = bytes;
      return http.Response.fromStream(await _client.send(request));
    }, timeout: Duration(minutes: 2 + bytes.length ~/ (1 << 20)));
    if (r.statusCode == 401 && !_asksTwoStep(r)) {
      _signedOut = true;
      _error = tr.serverSignedOutAt(base);
      notifyListeners();
    }
    if (r.statusCode < 200 || r.statusCode > 299) {
      throw ServerException(_why(r), status: r.statusCode);
    }
    if (r.body.isEmpty) return null;
    try {
      return jsonDecode(r.body);
    } on FormatException {
      return null;
    }
  }

  /// A file the server answers with (a computer's log), as its bytes.
  /// With [body], asked for by POST with it as JSON (a backup locked with
  /// a passphrase on the way).
  Future<List<int>> apiBytes(String path, {Map<String, Object?>? body}) async {
    final base = url;
    if (base == null) throw ServerException(tr.serverSignedOut);
    final r = await _send(
      () => body == null
          ? _client.get(Uri.parse('$base/api$path'), headers: _auth)
          : _client.post(
              Uri.parse('$base/api$path'),
              headers: <String, String>{
                ..._auth,
                'Content-Type': 'application/json',
              },
              body: jsonEncode(body),
            ),
    );
    if (r.statusCode != 200) throw ServerException(_why(r));
    return r.bodyBytes;
  }

  /// What the server keeps of this person's synced connections: the
  /// versions (newest first), or null when it doesn't do that.
  Future<SyncStatus?> syncStatus() async {
    final base = url;
    if (base == null) throw ServerException(tr.serverSignedOut);
    final r = await _send(
      () => _client.get(Uri.parse('$base/api/me/sync'), headers: _auth),
    );
    if (r.statusCode == 404) return null;
    if (r.statusCode != 200) throw ServerException(_why(r));
    return SyncStatus.fromJson(jsonDecode(r.body) as Map<String, Object?>);
  }

  /// One kept version's bytes ([version] null: the latest).
  Future<Uint8List> syncPull([int? version]) async {
    final bytes = await apiBytes('/me/sync/${version ?? 'latest'}');
    return Uint8List.fromList(bytes);
  }

  /// Keeps [sealed] as the next version, made from version [base] (0: none
  /// yet). Throws [SyncConflict] when another device has synced since.
  ///
  /// [mark] and [epoch] are what this device last saw of the server's
  /// (see [SyncStatus]): a push made before a Delete from the Server is
  /// refused ([SyncDeletedElsewhere]), and one made against data since
  /// restored from a backup is a conflict. [rekey] says this version is the
  /// first under a new sync passphrase.
  Future<int> syncPush(
    Uint8List sealed, {
    required int base,
    required String device,
    String? mark,
    String? epoch,
    bool rekey = false,
  }) async {
    final root = url;
    if (root == null) throw ServerException(tr.serverSignedOut);
    final r = await _send(
      () => _client.put(
        Uri.parse('$root/api/me/sync').replace(
          queryParameters: <String, String>{
            'base': '$base',
            'device': device,
            'mark': ?mark,
            'epoch': ?epoch,
            if (rekey) 'rekey': '1',
          },
        ),
        headers: <String, String>{
          ..._auth,
          'Content-Type': 'application/octet-stream',
        },
        body: sealed,
      ),
    );
    if (r.statusCode == 409) {
      final body = jsonDecode(r.body) as Map<String, Object?>;
      throw SyncConflict(SyncStatus.fromJson(body));
    }
    if (r.statusCode == 410) throw const SyncDeletedElsewhere();
    if (r.statusCode != 200) throw ServerException(_why(r));
    return ((jsonDecode(r.body) as Map)['version'] as num).toInt();
  }

  /// Gives the server a small picture (PNG) of computer [device]'s screen, for
  /// its page's list. The server may not keep pictures; that isn't an error.
  Future<void> uploadPicture(int device, Uint8List png) async {
    final base = url;
    if (base == null) return;
    await _client
        .put(
          Uri.parse('$base/api/devices/$device/picture'),
          headers: <String, String>{..._auth, 'Content-Type': 'image/png'},
          body: png,
        )
        .timeout(const Duration(seconds: 20));
  }

  /// Gives the server a small picture (PNG) of one of this person's own
  /// hosts kept in step with it ([client], the app's id for it), so the web
  /// console's card shows it too. One the server doesn't have, or a server
  /// that doesn't keep pictures, isn't an error.
  Future<void> uploadHostPicture(String client, Uint8List png) async {
    final base = url;
    if (base == null) return;
    await _client
        .put(
          _hostPictureUri(base, client),
          headers: <String, String>{..._auth, 'Content-Type': 'image/png'},
          body: png,
        )
        .timeout(const Duration(seconds: 20));
  }

  /// Tells the server this app no longer keeps this person's hosts in step
  /// (Show My Hosts in the Web Console off), so the web console stops
  /// marking them synced. Best effort: an older server, or none reached,
  /// lets it lapse after a month.
  Future<void> stopHostSync() async {
    final base = url;
    if (base == null || !signedIn) return;
    try {
      await _client
          .delete(Uri.parse('$base/api/hosts/sync'), headers: _auth)
          .timeout(const Duration(seconds: 10));
    } on Object {
      // Nothing to do about it here.
    }
  }

  /// Where this person's picture of a host is kept: one shared with them by
  /// the server's id for it, one of their own by the app's.
  Uri _hostPictureUri(String base, String client) =>
      client.startsWith(Host.sharedPrefix)
      ? Uri.parse(
          '$base/api/hosts/${Uri.encodeComponent(client.substring(Host.sharedPrefix.length))}/picture',
        )
      : Uri.parse(
          '$base/api/hosts/client/${Uri.encodeComponent(client)}/picture',
        );

  /// This person's picture of a host ([client]) as the server keeps it, from
  /// its web desktop; null when it has none.
  Future<Uint8List?> hostPicture(String client) async {
    final base = url;
    if (base == null) return null;
    try {
      final r = await _client
          .get(_hostPictureUri(base, client), headers: _auth)
          .timeout(const Duration(seconds: 20));
      return r.statusCode == 200 ? r.bodyBytes : null;
    } on Object {
      return null;
    }
  }

  /// Forgets everything the server keeps of this person's connections.
  /// Deletes every kept version; the server's new mark (see [SyncStatus.mark]),
  /// '' from a server before marks.
  Future<String> syncDelete() async {
    final r = await api('DELETE', '/me/sync');
    return r is Map && r['mark'] is String ? r['mark'] as String : '';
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
    return HelpLink(
      token: body['token'] as String,
      url: body['url'] as String,
      code: body['code'] as String?,
      codePage: body['code_page'] as String?,
      command: body['command'] as String?,
      qr: body['qr'] as String?,
      expires: (body['expires'] as num?)?.toInt(),
    );
  }

  /// Cancel Code: the link taken back before anyone used it.
  Future<void> cancelHelpLink(HelpLink link) async {
    final base = url;
    if (base == null) throw ServerException(tr.serverSignedOut);
    final r = await _send(
      () => _client.delete(
        Uri.parse('$base/api/join-links/${link.token}'),
        headers: _auth,
      ),
    );
    if (r.statusCode != 200) throw ServerException(_why(r));
  }

  /// The computer a help link brought, once it's up: its host, for
  /// connecting; null while they haven't run it yet.
  Future<Host?> helped(HelpLink link) async => (await helpProgress(link)).host;

  /// How far someone being helped has got: whether they've opened the help
  /// page, and their computer's host once it's up.
  Future<({bool opened, Host? host, bool ranOut})> helpProgress(HelpLink link) async {
    final base = url;
    if (base == null) return (opened: false, host: null, ranOut: false);
    final r = await _send(
      () => _client.get(
        Uri.parse('$base/api/join-links/${link.token}'),
        headers: _auth,
      ),
    );
    if (r.statusCode != 200) return (opened: false, host: null, ranOut: false);
    final body = jsonDecode(r.body) as Map;
    final opened = body['opened'] == true;
    // Its hour up (or taken back) before anyone used it.
    final ranOut = body['usable'] == false && body['joined'] == null;
    if (body['online'] != true || body['device'] is! num) {
      return (opened: opened, host: null, ranOut: ranOut);
    }
    await refresh();
    final id = '$hostPrefix${(body['device'] as num).toInt()}';
    for (final h in hosts) {
      if (h.id == id) return (opened: true, host: h, ranOut: false);
    }
    return (opened: opened, host: null, ranOut: false);
  }

  /// The server's computer a host stands for, if it is one.
  ServerDevice? deviceFor(Host host) {
    if (!host.fromServer) return null;
    final id = int.tryParse(host.id.substring(hostPrefix.length));
    if (id == null) return null;
    for (final d in _devices) {
      if (d.id == id) return d;
    }
    return _invited[id]?.device;
  }

  /// Opens a helper invite [link] (Invite a Helper) on this server: the
  /// invited computer's entry, asked for without using the invite (that's
  /// the offer's, as the person there is asked), kept beside the list with
  /// its code, and its host to connect to. Throws [ServerException] with
  /// the [ServerException.status] the server answered (410: the invite
  /// doesn't work) and [ServerException.missing] for a server from before
  /// it could be asked.
  Future<Host> openInvite(HelperInviteLink link) async {
    final base = url;
    if (base == null) throw ServerException(tr.serverSignedOut);
    final r = await _send(
      () => _client.get(
        Uri.parse('$base/api/devices/${link.id}/invited').replace(
          queryParameters: <String, String>{'invite': link.code},
        ),
        headers: _auth,
      ),
    );
    if (r.statusCode != 200) {
      throw ServerException(
        _why(r),
        status: r.statusCode,
        missing: r.statusCode == 404 && r.body.trim() == 'Not found',
      );
    }
    final Object? body;
    try {
      body = jsonDecode(r.body);
    } on FormatException {
      throw ServerException(tr.serverNotPeriscope);
    }
    if (body is! Map) throw ServerException(tr.serverNotPeriscope);
    final device = ServerDevice.fromJson(body.cast<String, Object?>());
    _invited[device.id] = (device: device, code: link.code);
    notifyListeners();
    final host = hostOf(device);
    if (host == null) throw ServerException(tr.serverSignedOut);
    return host;
  }

  /// The computers as hosts, for the list and for sessions: reached through
  /// the server, so their address is its.
  List<Host> get hosts {
    final server = Uri.tryParse(url ?? '');
    if (server == null) return const <Host>[];
    final port = server.hasPort
        ? server.port
        : (server.scheme == 'http' ? 80 : 443);
    return <Host>[for (final d in _devices) _host(d, server, port)];
  }

  /// [device] as a host, as [hosts] has it (an invited one too); null when
  /// signed out.
  Host? hostOf(ServerDevice device) {
    final server = Uri.tryParse(url ?? '');
    if (server == null) return null;
    final port = server.hasPort
        ? server.port
        : (server.scheme == 'http' ? 80 : 443);
    return _host(device, server, port);
  }

  Host _host(ServerDevice d, Uri server, int port) => Host(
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
          group: d.group.isEmpty ? null : d.group,
          tags: d.tags,
          notes: switch ((d.temporary, d.viewer)) {
            (true, null) => tr.serverHelpSession,
            (true, final v?) =>
              '${tr.serverHelpSession}, ${tr.serverInUseBy(v)}',
            (false, final v?) => tr.serverInUseBy(v),
            (false, null) => null,
          },
        );

  /// Whether a server computer is on, as the server knows it: off, it's
  /// asleep when the server can wake it.
  Reachability statusOf(Host host) => switch (deviceFor(host)) {
    null => Reachability.unknown,
    final d when d.online => Reachability.reachable,
    final d when d.canWake => Reachability.sleeping,
    _ => Reachability.unreachable,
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
    // Each second while an agent updates, so each step shows (as the web
    // console's list); every 10 s otherwise.
    final fast = _updateUnderWay;
    if (want && (_every == null || fast != _everyFast)) {
      _every?.cancel();
      _everyFast = fast;
      _every = Timer.periodic(
        Duration(seconds: fast ? 1 : 10),
        (_) => refresh(),
      );
    } else if (!want) {
      _every?.cancel();
      _every = null;
    }
  }

  bool _everyFast = false;

  /// Computers told to update from here, by id, and when: "Updating…" on
  /// their cards until their agent says how it's going (or, saying
  /// nothing for 12 s, or no longer behind, they're let go).
  final Map<int, DateTime> _updating = <int, DateTime>{};

  /// Whether computer [id] was told to update a moment ago.
  bool updatingAgent(int id) => _updating.containsKey(id);

  /// Marks computer [id] as told to update (or, [on] false, not after all).
  void markUpdating(int id, {bool on = true}) {
    if (on) {
      _updating[id] = DateTime.now();
    } else {
      _updating.remove(id);
    }
    _schedule();
    notifyListeners();
  }

  bool get _updateUnderWay =>
      _updating.isNotEmpty ||
      // A computer restarting: each step on its card as it goes.
      _devices.any((d) => restartWaiting(d.restart)) ||
      _devices.any(
        (d) =>
            d.agent == 'behind' &&
            d.update != null &&
            d.update!['state'] != 'failed',
      );

  /// Lets go of computers told to update whose agent has moved on (or never
  /// answered), from the list just fetched.
  void _settleUpdating() {
    final now = DateTime.now();
    _updating.removeWhere((id, at) {
      final d = _devices.where((x) => x.id == id).firstOrNull;
      return d == null ||
          d.agent != 'behind' ||
          (d.update == null && now.difference(at).inSeconds > 12);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final front = state == AppLifecycleState.resumed;
    if (front == _inFront) return;
    _inFront = front;
    _schedule();
    // Back from somewhere else: the other address may be the one now.
    if (front) _resolvedAt = null;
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

/// A recording's download stopped with Cancel.
class RecordingCanceled implements Exception {
  const RecordingCanceled();
}
