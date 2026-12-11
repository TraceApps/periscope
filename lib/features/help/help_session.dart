import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/platform/help_device.dart';
import '../../l10n/l10n.dart';
import '../chat/chat_view.dart';
import '../../src/rust/api/help.dart' as rust;
import '../server/periscope_server.dart';

/// Where a Get Help session is.
enum HelpStage {
  /// Nothing yet: the code and the server to type.
  start,

  /// The link checked: who it's from, and Start.
  ready,

  /// Enrolled and connected: waiting for the helper.
  waiting,

  /// Someone asks to see the screen ([HelpSession.asking]).
  asking,

  /// The helper is watching ([HelpSession.watcher]).
  watching,

  /// Over: ended here, by the helper, or the link ran out.
  ended,
}


/// A file the helper sent ([fetched] false: its name, and where it's saved,
/// to open it by), or fetched (they downloaded it from the phone; [id], the
/// transfer while it's on its way, numbered by the session). [stopped]: the
/// person stopped it.
class HelpFile {
  const HelpFile({required this.name, this.uri, this.fetched = false, this.id, this.stopped = false, this.saving = false});
  final String name;
  final String? uri;
  final bool fetched;
  final int? id;
  final bool stopped;

  /// Being put in Downloads (sent, whole).
  final bool saving;
}

/// A file on its way: the helper sending it here ([incoming]) or fetching
/// it; [done] of [size] bytes (null: not known).
class HelpTransfer {
  const HelpTransfer({required this.id, required this.name, required this.incoming, required this.done, this.size});
  final int id;
  final String name;
  final bool incoming;
  final int done;
  final int? size;
}

/// What the helper may reach of the phone's files.
enum HelpFilesScope {
  /// Only the files the person picks (and what the helper sends).
  picked,

  /// The phone's storage, to look at and download.
  browse,

  /// The phone's storage, to change too.
  change,
}

/// The help session's Rust side ([rust]), behind a seam for tests.
class HelpBridge {
  const HelpBridge();

  Future<rust.HelpIdentity> newIdentity() => rust.helpNewIdentity();

  Stream<rust.HelpEvent> start(String identity, String about, String filesDir) =>
      rust.helpStart(identity: identity, aboutJson: about, filesDir: filesDir);

  Future<String> open({
    required String offer,
    required String by,
    required bool ask,
    required int rights,
    required String? relay,
    required String? token,
    required List<String> stun,
    required String server,
  }) => rust.helpOpen(
    offer: offer,
    by: by,
    ask: ask,
    rights: rights,
    relay: relay,
    token: token,
    stun: stun,
    server: server,
  );

  void answer(String answer) => rust.helpAnswer(answer: answer);
  void chat(String id, String from, String text) => rust.helpChat(id: id, from: from, text: text);
  void chatSeen(String id) => rust.helpChatSeen(id: id);
  void chatTyping(bool on) => rust.helpChatTyping(typing: on);
  void setAbout(String about) => rust.helpSetAbout(aboutJson: about);
  void setFiles(String root, String received, String shared, {required bool writable}) =>
      rust.helpSetFiles(root: root, received: received, shared: shared, writable: writable);
  void stopTransfer(int id) => rust.helpStopTransfer(id: id);
  void stop() => rust.helpStop();
}

/// Get Help: this phone or tablet shared with someone helping, through
/// their Periscope Server, as a computer is with Help Someone. The person
/// types the code the helper reads out (or opens the link from the
/// server's /help page); the device enrolls as a temporary computer, keeps
/// the server's connection, and asks the person before the helper sees
/// anything. Control (taps and typing) only when they've turned it on.
class HelpSession extends ChangeNotifier {
  HelpSession({
    http.Client? client,
    this._bridge = const HelpBridge(),
    Future<WebSocket> Function(Uri url, Map<String, String> headers)? connect,
    @visibleForTesting bool? deviceSupported,
    @visibleForTesting String? filesDir,
  }) : _client = client ?? http.Client(),
       _connect = connect ?? ((url, headers) => WebSocket.connect(url.toString(), headers: headers)),
       _device = deviceSupported ?? HelpDevice.supported,
       _filesDirGiven = filesDir {
    // Seen and typing go to the helper only once theirs says them (live).
    chat
      ..onTyping = _bridge.chatTyping
      ..onSeen = _bridge.chatSeen;
  }

  final http.Client _client;
  final HelpBridge _bridge;
  final Future<WebSocket> Function(Uri, Map<String, String>) _connect;
  final bool _device;

  HelpStage _stage = HelpStage.start;
  HelpStage get stage => _stage;

  /// Why the last step failed, for the screen to say.
  String? error;

  /// Busy with a request (checking the code, enrolling).
  bool busy = false;

  /// The server, as https://..., and the link's token.
  String? server;
  String? _token;

  /// Who made the link (the helper).
  String? inviter;

  /// Who asks to see the screen now, and the code both see.
  ({String by, String code})? asking;

  /// Who's watching.
  String? watcher;

  /// Whether control is turned on in Settings (Accessibility).
  bool controlOn = false;

  /// Android 13 and later with notifications off for Periscope: its Stop,
  /// and word of a helper's message or question while the person is in
  /// another app, can't show, and the page says so.
  bool notificationsOff = false;

  /// What Periscope is still allowed once it's over, that Android won't let
  /// it turn off itself (the ended page lists them, each with its setting):
  /// "control", "allFiles", "overlay".
  Set<String> stillAllowed = const <String>{};

  /// Whether the person let the helper only watch.
  bool viewOnly = false;

  /// On a call that keeps control from being turned on (Android 16).
  bool callBlocksControl = false;

  /// Whether the helper's pointing can be shown here (control on, or
  /// Display Over Other Apps allowed).
  bool canPoint = false;

  /// Whether the helper may tap and type: control on, and not only allowed
  /// to watch.
  bool get canControl => controlOn && !viewOnly;

  /// Changes with every ask and every helper gone: an answer given to an
  /// ask that's since gone does nothing.
  int _asks = 0;

  /// The screen kept shared for a moment after the helper's connection
  /// dropped, so coming straight back doesn't ask Android again: as long
  /// as the Rust side lets them straight back in (host.rs BACK_WITHIN).
  Timer? _shareGrace;
  static const Duration _shareKept = Duration(seconds: 30);

  /// The conversation with the helper, as a session's chat (ChatThread).
  /// Messages written with nobody watching wait, and go when someone's in.
  final ChatController chat = ChatController();
  int _said = 0;

  /// The helper's viewer says Sent, Seen and typing: from now on so does
  /// this side (one from before never does, and would leave Sending).
  void _helperLive() {
    if (chat.live) return;
    chat.live = true;
    chatInSight();
  }

  /// Whether the conversation is in front of the person now (someone's
  /// watching and Periscope is what they're looking at): what the helper
  /// wrote is then Seen. The screen calls it when the app comes and goes.
  void chatInSight() => chat.shown = watcher != null && !_away;

  /// The last helper who watched: "Waiting for {name}" while they're back
  /// to it; before anyone's been in, "Waiting for someone to join".
  String? lastWatcher;

  /// Files the helper sent or fetched, newest last.
  final List<HelpFile> received = <HelpFile>[];

  /// Files on their way now, in the order the helper started them.
  List<HelpTransfer> transfers = const <HelpTransfer>[];

  /// The one on its way as [id], if it still is.
  HelpTransfer? transfer(int? id) => id == null ? null : transfers.where((t) => t.id == id).firstOrNull;

  /// What the helper may reach; [storageWanted], the scope asked for while
  /// Android's All files access is being given.
  HelpFilesScope filesScope = HelpFilesScope.picked;
  HelpFilesScope? storageWanted;

  /// The session's files folder (Received, Shared), on a device: null
  /// where there's none.
  String? _filesDir;
  final String? _filesDirGiven;

  /// Whether the device's sound is shared, and whether it can be (Android
  /// 10 and later); [soundDenied] when the permission wasn't given.
  bool soundOn = false;
  bool soundDenied = false;
  bool _soundPossible = false;
  bool get canShareSound => _soundPossible && watcher != null;

  /// Whether the person can share files with the helper now (only their
  /// own picks; with the storage shared, it's all there already).
  bool get canShareFiles => _filesDir != null && watcher != null && !viewOnly && filesScope == HelpFilesScope.picked;

  /// Whether the files the helper can reach can be chosen here (a phone).
  bool get canChooseFiles => _device && _filesDir != null;

  /// Draw: the helper's strokes are shown over other apps where pointing
  /// is (the same overlay), and they're in the shared screen too.
  Map<String, Object?> _drawAbout() => <String, Object?>{'draws': canPoint, 'draws_in_picture': true};

  /// Who's drawing, for "{name} is drawing": the stroke's name, else the
  /// one watching, without their device ("Sam", not "Sam (Chrome on
  /// Linux)"), as the agent's pill and the Help page say it.
  @visibleForTesting
  static String drawerName(String json, String? watcher) {
    String person(String name) => name.split(' (').first.trim();
    try {
      final name = (jsonDecode(json) as Map<String, Object?>)['name'];
      if (name is String && person(name).isNotEmpty) return person(name);
    } on Object {
      // Said without it.
    }
    return person(watcher ?? '');
  }

  List<String> _limits() => <String>[
    if (!controlOn) 'control',
    if (_filesDir == null) 'files',
    'clipboard',
    // Told, so the helper isn't left pointing at nothing.
    if (!canPoint) 'point',
  ];

  WebSocket? _socket;
  StreamSubscription<rust.HelpEvent>? _events;
  Map<String, Object?> _about = const <String, Object?>{};
  String _deviceName = 'Android';
  int? _deviceId;
  String? _secret;
  bool _over = false;

  /// A server's /help page link, or the app's own (`periscope://help?link=`
  /// with one inside): its server and token.
  static ({String server, String token})? parseLink(String link) {
    var l = link.trim();
    final app = Uri.tryParse(l);
    if (app != null && app.scheme == 'periscope' && app.host == 'help') {
      l = app.queryParameters['link'] ?? '';
    }
    final u = Uri.tryParse(l);
    if (u == null || !u.hasScheme) return null;
    final at = u.pathSegments.indexWhere((s) => s == 'help' || s == 'join');
    if (at < 0 || at + 1 >= u.pathSegments.length) return null;
    final token = u.pathSegments[at + 1];
    if (token.isEmpty) return null;
    final base = u.replace(pathSegments: u.pathSegments.sublist(0, at), query: null, fragment: null).toString();
    return (server: PeriscopeServer.normalize(base), token: token);
  }

  /// The nine digits of [typed], or null.
  static String? digits(String typed) {
    final d = typed.replaceAll(RegExp(r'\D'), '');
    return d.length == 9 ? d : null;
  }

  void _set(HelpStage s) {
    _stage = s;
    notifyListeners();
  }

  Future<Map<String, Object?>> _call(String method, String path, [Object? body]) async {
    final uri = Uri.parse('$server/api$path');
    final http.Response r;
    try {
      final request = http.Request(method, uri);
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      r = await http.Response.fromStream(await _client.send(request)).timeout(const Duration(seconds: 20));
    } on Exception {
      throw HelpException(tr.getHelpUnreachable(server ?? ''));
    }
    Object? decoded;
    try {
      decoded = jsonDecode(r.body);
    } on FormatException {
      decoded = null;
    }
    if (r.statusCode < 200 || r.statusCode > 299) {
      final why = decoded is Map && decoded['error'] is String ? decoded['error'] as String : tr.serverAnswered(r.statusCode);
      throw HelpException(why);
    }
    return decoded is Map ? decoded.cast<String, Object?>() : const <String, Object?>{};
  }

  /// The code typed at [address], or a link: who it's from, then [HelpStage.ready].
  Future<void> check({String? address, String? code, String? link}) async {
    error = null;
    busy = true;
    notifyListeners();
    try {
      if (link != null) {
        final parsed = parseLink(link);
        if (parsed == null) throw HelpException(tr.getHelpBadLink);
        server = parsed.server;
        _token = parsed.token;
      } else {
        final d = digits(code ?? '');
        if (d == null) throw HelpException(tr.getHelpCodeShort);
        if ((address ?? '').trim().isEmpty) throw HelpException(tr.getHelpNoServer);
        server = PeriscopeServer.normalize(address!);
        final found = await _call('POST', '/help-code', <String, Object?>{'code': d});
        _token = found['token'] as String?;
      }
      final info = await _call('GET', '/join/${_token ?? ''}');
      if (info['help'] != true) throw HelpException(tr.helpLinkBadBody);
      inviter = info['inviter'] as String? ?? tr.getHelpSomeone;
      if (info['used'] == true) throw HelpException(tr.helpUsedBody(inviter!));
      if (info['usable'] == false) throw HelpException(tr.helpExpiredBody(inviter!));
      _set(HelpStage.ready);
    } on HelpException catch (e) {
      error = e.message;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Joins as a temporary computer and waits for the helper.
  Future<void> begin() async {
    if (_stage != HelpStage.ready) return;
    error = null;
    busy = true;
    notifyListeners();
    try {
      final device = _device ? await HelpDevice.device() : const <String, Object?>{};
      final model = '${device['model'] ?? ''}'.trim();
      final maker = '${device['manufacturer'] ?? ''}'.trim();
      _deviceName = model.isEmpty
          ? 'Android'
          : (maker.isNotEmpty && !model.toLowerCase().startsWith(maker.toLowerCase()) ? '${_title(maker)} $model' : model);
      final release = '${device['release'] ?? ''}';
      _soundPossible = _device && ((device['sdk'] as num?)?.toInt() ?? 0) >= 29;
      _filesDir = _filesDirGiven ?? (_device ? '${(await getApplicationSupportDirectory()).path}/help-files' : null);
      // Nothing left from a session before.
      _clearFiles();
      // Asked on the way in, so the session's notification (with Stop)
      // shows, and the helper's messages and questions reach the person in
      // another app.
      notificationsOff = _device && !await HelpDevice.askNotifications();
      controlOn = _device && await HelpDevice.controlEnabled();
      canPoint = _device && await HelpDevice.canPoint();
      _about = <String, Object?>{
        'id': 'android',
        'name': release.isEmpty ? 'Android' : 'Android $release',
        'version': release,
        'host': _deviceName,
        'encoder': 'MediaCodec',
        'chat': true,
        'files': _filesDir != null,
        'limits': _limits(),
        ..._drawAbout(),
      };
      final identity = await _bridge.newIdentity();
      final enrolled = await _call('POST', '/enroll', <String, Object?>{
        'token': _token,
        'fingerprint': identity.fingerprint,
        'name': _deviceName,
        'about': _about,
      });
      _deviceId = (enrolled['device'] as num?)?.toInt();
      _secret = enrolled['secret'] as String?;
      inviter = enrolled['owner'] as String? ?? inviter;
      if (_deviceId == null || _secret == null) throw HelpException(tr.serverAnswered(200));
      _events = _bridge.start(identity.text, jsonEncode(_about), _filesDir ?? '').listen(_event);
      if (_device) {
        HelpDevice.listen(stopped: () => unawaited(end()), reply: say);
        // Kept running from now to the end, with its notification, so the
        // helper's return or a message still reaches the phone while the
        // person is in another app.
        await HelpDevice.keepSession(
          title: tr.getHelpOnTitle,
          text: tr.getHelpOnBody(inviter ?? tr.getHelpSomeone),
          stop: tr.getHelpStop,
          channelName: tr.getHelpSharingChannel,
        );
      }
      _set(HelpStage.waiting);
      unawaited(_keepConnected());
    } on HelpException catch (e) {
      error = e.message;
    } on Exception catch (e) {
      error = '$e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  static String _title(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// The server's connection, kept up until the session ends: a dropped
  /// network reconnects (1 s, doubling to a minute); the server refusing it
  /// (the helper ended the session, or it ran out) ends it here.
  Future<void> _keepConnected() async {
    var wait = const Duration(seconds: 1);
    while (!_over) {
      final ws = server!.replaceFirst(RegExp('^http'), 'ws');
      try {
        final socket = await _connect(Uri.parse('$ws/api/agent'), <String, String>{
          'Authorization': 'Bearer $_deviceId.$_secret',
        });
        socket.pingInterval = const Duration(seconds: 30);
        _socket = socket;
        wait = const Duration(seconds: 1);
        socket.add(jsonEncode(<String, Object?>{
          'type': 'hello',
          'about': _about,
          'agent': <String, Object?>{'version': 'app', 'runs_as': 'help'},
          'machine': <String, Object?>{},
        }));
        if (watcher != null) _status(watcher);
        await for (final data in socket) {
          if (data is String) await _message(data);
        }
      } on WebSocketException catch (e) {
        // Refused at the door: the session is over (401), or the computer
        // was removed (410).
        final code = e.httpStatusCode;
        if (code == 401 || code == 410) {
          await end(byHelper: true);
          return;
        }
      } on Exception {
        // The network: tried again below.
      }
      _socket = null;
      if (_over) return;
      await Future<void>.delayed(wait);
      wait = wait * 2 > const Duration(minutes: 1) ? const Duration(minutes: 1) : wait * 2;
    }
  }

  Future<void> _message(String data) async {
    final Object? m;
    try {
      m = jsonDecode(data);
    } on FormatException {
      return;
    }
    // End Session on the server: the phone has no way to drop only the
    // one watching, so the help session ends, as when the helper ends it.
    if (m is Map && m['type'] == 'disconnect') {
      if (watcher != null) unawaited(end(byHelper: true));
      return;
    }
    if (m is! Map || m['type'] != 'connect') return;
    final id = m['id'];
    try {
      final answer = await _bridge.open(
        offer: m['offer'] as String? ?? '',
        by: m['by'] as String? ?? tr.getHelpSomeone,
        // A help session always asks first, whatever the server says.
        ask: true,
        rights: (m['rights'] as num?)?.toInt() ?? 7,
        relay: m['relay'] as String?,
        token: m['token'] as String?,
        stun: <String>[for (final s in (m['stun'] as List?) ?? const <Object?>[]) if (s is String) s],
        server: server!,
      );
      _socket?.add(jsonEncode(<String, Object?>{'type': 'answer', 'id': id, 'sdp': answer}));
    } on Object catch (e) {
      _socket?.add(jsonEncode(<String, Object?>{'type': 'refused', 'id': id, 'error': '$e'}));
    }
  }

  void _status(String? viewer) {
    _socket?.add(jsonEncode(<String, Object?>{'type': 'status', 'viewer': viewer}));
  }

  Future<void> _event(rust.HelpEvent e) async {
    switch (e) {
      case rust.HelpEvent_Asking(:final by, :final code):
        _asks++;
        asking = (by: by, code: code);
        viewOnly = false;
        _set(HelpStage.asking);
        // In another app (as during help, mostly): said in a notification
        // that opens Periscope, where Allow and Deny are.
        if (_device && _away) {
          unawaited(HelpDevice.alert(
            kind: 'ask',
            title: tr.getHelpAskAgainTitle(by),
            text: tr.getHelpAskAgainBody,
            channelName: tr.getHelpAlertsChannel,
          ));
        }
      case rust.HelpEvent_ChatAck(:final id):
        _helperLive();
        chat.acked(id);
      case rust.HelpEvent_ChatSeen(:final id):
        _helperLive();
        chat.seen(id);
      case rust.HelpEvent_ChatTyping(:final typing):
        _helperLive();
        chat.typing(typing);
      case rust.HelpEvent_ChatUnsent(:final id):
        // Nobody was watching after all: it waits, and goes when they are.
        for (final m in chat.messages) {
          if (m.mine && m.id == id) {
            m
              ..acked = false
              ..waiting = true;
          }
        }
        notifyListeners();
      case rust.HelpEvent_Watching(:final by, :final viewOnly):
        watcher = by;
        chatInSight();
        // As they were let in: a helper back after a drop keeps what
        // they had, whatever was asked of whoever came between.
        if (by != null) this.viewOnly = viewOnly;
        _status(by);
        if (by != null) {
          _shareGrace?.cancel();
          _shareGrace = null;
          // Let back in after a dropped connection (not asked): the screen
          // shared again (still shared, within a moment).
          if (_device) {
            final shared = await HelpDevice.startCapture(
              title: tr.getHelpSharingTitle(by),
              text: tr.getHelpSharingBody,
              stop: tr.getHelpStop,
              channelName: tr.getHelpSharingChannel,
            );
            // Ended while Android asked: nothing left to share with.
            if (_over) {
              if (shared) await HelpDevice.stopCapture();
              return;
            }
            if (!shared) return end();
          }
          // Gone again while Android asked.
          if (watcher != by) return;
          lastWatcher = by;
          _set(HelpStage.watching);
          _sendWaiting();
        } else {
          // Nobody watching, or the one asking gone: the question too.
          _asks++;
          asking = null;
          if (_device) _keepSharingAMoment();
          if (!_over) _set(HelpStage.waiting);
        }
      case rust.HelpEvent_Point(:final x, :final y):
        if (_device && canPoint) await HelpDevice.point(x, y);
      case rust.HelpEvent_Draw(:final json):
        if (_device && canPoint) await HelpDevice.draw(json, tr.drawIsDrawing(drawerName(json, watcher)));
      case rust.HelpEvent_Received(:final path):
        final name = path.split(Platform.pathSeparator).last;
        final dir = _filesDir;
        // Listed at once (its row on its way is gone), Open once it's in
        // Downloads, which for a big file takes a moment.
        final listed = HelpFile(name: name, saving: _device);
        received.add(listed);
        notifyListeners();
        HelpFile done;
        if (dir != null && path.startsWith(dir)) {
          // In Periscope's own folder: put in Downloads, where it's looked for.
          final saved = _device ? await HelpDevice.saveDownload(path) : null;
          done = HelpFile(name: saved?['name'] ?? name, uri: saved?['uri']);
        } else {
          // Already in the storage, where they put it: made known there.
          done = HelpFile(name: name, uri: _device ? await HelpDevice.scanFile(path) : null);
        }
        final i = received.indexOf(listed);
        if (i >= 0) received[i] = done;
        notifyListeners();
      case rust.HelpEvent_Fetched(:final id, :final path):
        received.add(HelpFile(name: path.split(Platform.pathSeparator).last, fetched: true, id: id));
        notifyListeners();
      case rust.HelpEvent_TransferStopped(:final id):
        _stopped(id);
      case rust.HelpEvent_Transfers(:final transfers):
        this.transfers = <HelpTransfer>[
          for (final t in transfers)
            HelpTransfer(
              id: t.id,
              name: t.path.split(Platform.pathSeparator).last,
              incoming: t.incoming,
              done: t.done,
              size: t.size < 0 ? null : t.size,
            ),
        ];
        notifyListeners();
      case rust.HelpEvent_Chat(:final id, :final from, :final text, :final at):
        if (chat.has(id, mine: false)) return;
        chat.add(ChatMessage(
          id: id,
          mine: false,
          from: from,
          text: text,
          at: at > BigInt.zero ? DateTime.fromMillisecondsSinceEpoch(at.toInt() * 1000) : DateTime.now(),
        ));
        notifyListeners();
        // In another app: a notification, answered where it's read.
        if (_device && _away) {
          unawaited(HelpDevice.alert(
            kind: 'chat',
            title: from,
            text: text,
            channelName: tr.getHelpAlertsChannel,
            reply: tr.getHelpReply,
            ended: tr.getHelpReplyEnded,
          ));
        }
      default:
        if (canControl && _device) await HelpDevice.gesture(gesture(e));
    }
  }

  /// One of the helper's gestures as the device's channel takes it.
  @visibleForTesting
  static Map<String, Object?> gesture(rust.HelpEvent e) => switch (e) {
    rust.HelpEvent_Tap(:final x, :final y) => <String, Object?>{'kind': 'tap', 'x': x, 'y': y},
    rust.HelpEvent_LongPress(:final x, :final y, :final ms) => <String, Object?>{'kind': 'longPress', 'x': x, 'y': y, 'ms': ms},
    rust.HelpEvent_Swipe(:final xs, :final ys, :final ms) => <String, Object?>{
      'kind': 'swipe',
      'xs': xs.toList(),
      'ys': ys.toList(),
      'ms': ms,
    },
    rust.HelpEvent_Scroll(:final x, :final y, :final dx, :final dy) => <String, Object?>{
      'kind': 'scroll',
      'x': x,
      'y': y,
      'dx': dx,
      'dy': dy,
    },
    rust.HelpEvent_Text(:final text) => <String, Object?>{'kind': 'text', 'text': text},
    rust.HelpEvent_Key(:final key) => <String, Object?>{'kind': 'key', 'key': key},
    _ => const <String, Object?>{},
  };

  /// The person's answer to [asking]: the screen shared first (Android's
  /// own prompt), then the helper let in to watch, or to watch and control.
  /// [code]: the ask answered, as shown; nothing if it's no longer the one
  /// asking.
  Future<void> answer({required bool allow, bool viewOnly = false, String? code}) async {
    final ask = asking;
    if (ask == null || (code != null && ask.code != code)) return;
    asking = null;
    final asks = _asks;
    if (!allow) {
      _bridge.answer('no');
      _set(HelpStage.waiting);
      return;
    }
    if (_device) {
      _shareGrace?.cancel();
      _shareGrace = null;
      final shared = await HelpDevice.startCapture(
        title: tr.getHelpSharingTitle(ask.by),
        text: tr.getHelpSharingBody,
        stop: tr.getHelpStop,
        channelName: tr.getHelpSharingChannel,
      );
      // Ended while Android asked: nothing left to share with.
      if (_over) {
        if (shared) await HelpDevice.stopCapture();
        return;
      }
      // They gave up while Android asked: nobody to share with.
      if (asks != _asks) {
        if (shared && watcher == null) _keepSharingAMoment();
        return;
      }
      if (!shared) {
        _bridge.answer('no');
        _set(HelpStage.waiting);
        return;
      }
    }
    this.viewOnly = viewOnly;
    _bridge.answer(viewOnly ? 'view' : 'yes');
    notifyListeners();
  }

  /// Sharing stopped unless the helper's back within a moment (or at
  /// once, the session over).
  void _keepSharingAMoment() {
    _shareGrace?.cancel();
    if (_over) {
      unawaited(HelpDevice.stopCapture());
      return;
    }
    _shareGrace = Timer(_shareKept, () {
      _shareGrace = null;
      if (watcher == null || _over) unawaited(HelpDevice.stopCapture());
    });
  }

  /// Control checked again (back from Settings): the helper told.
  Future<void> refreshControl() async {
    if (_device) callBlocksControl = await HelpDevice.callBlocksControl();
    // Back from giving All files access: the storage shared as asked.
    final wanted = storageWanted;
    if (wanted != null && _device && !_over && await HelpDevice.storageAccess()) await _applyFilesScope(wanted);
    if (!_device || _over || _stage == HelpStage.start || _stage == HelpStage.ready) {
      if (_device) controlOn = await HelpDevice.controlEnabled();
      notifyListeners();
      return;
    }
    final on = await HelpDevice.controlEnabled();
    final point = await HelpDevice.canPoint();
    if (on == controlOn && point == canPoint) {
      notifyListeners();
      return;
    }
    controlOn = on;
    canPoint = point;
    _about = <String, Object?>{..._about, 'limits': _limits(), ..._drawAbout()};
    _bridge.setAbout(jsonEncode(_about));
    notifyListeners();
  }

  /// Files the person picks, shared with the helper (in Browse Files,
  /// Shared), who's told in the chat.
  Future<void> shareFiles() async {
    final dir = _filesDir;
    if (dir == null || !canShareFiles) return;
    final names = await HelpDevice.pickFiles('$dir/Shared');
    if (names.isEmpty) return;
    say(tr.getHelpSharedFiles(names.join(', ')));
  }

  /// The device's sound shared, or not.
  Future<void> setSound(bool on) async {
    if (!_device) return;
    if (on) {
      soundOn = await HelpDevice.startSound();
      soundDenied = !soundOn;
    } else {
      await HelpDevice.stopSound();
      soundOn = false;
    }
    notifyListeners();
  }

  /// What the helper may reach, changed. The phone's storage needs All
  /// files access first: asked for, and taken up on coming back with it
  /// ([refreshControl]).
  Future<void> setFilesScope(HelpFilesScope scope) async {
    if (!canChooseFiles) return;
    if (scope == filesScope) {
      // Back to what it is: a choice still waiting on All files access is
      // withdrawn, so granting it later doesn't bring it back.
      if (storageWanted != null) {
        storageWanted = null;
        notifyListeners();
      }
      return;
    }
    if (scope != HelpFilesScope.picked && !await HelpDevice.storageAccess()) {
      storageWanted = scope;
      notifyListeners();
      if (!await HelpDevice.askStorage()) return;
    }
    await _applyFilesScope(scope);
  }

  Future<void> _applyFilesScope(HelpFilesScope scope) async {
    final dir = _filesDir;
    if (dir == null) return;
    storageWanted = null;
    if (scope == HelpFilesScope.picked) {
      _bridge.setFiles(dir, '$dir/Received', '$dir/Shared', writable: false);
    } else {
      final paths = await HelpDevice.storagePaths();
      if (paths == null) return;
      _bridge.setFiles(paths.root, paths.downloads, '', writable: scope == HelpFilesScope.change);
    }
    filesScope = scope;
    notifyListeners();
  }

  /// The person stops a file on its way: the helper is told, and the list
  /// says so once it's stopped ([_stopped]); one that ended first is as it
  /// ended.
  void stopTransfer(int id) {
    if (transfer(id) != null) _bridge.stopTransfer(id);
  }

  /// [id] stopped before it ended: a file sent, nothing of it kept; one
  /// fetched, they have part of it.
  void _stopped(int id) {
    final t = transfer(id);
    transfers = <HelpTransfer>[for (final x in transfers) if (x.id != id) x];
    final i = received.indexWhere((f) => f.id == id);
    if (i >= 0) {
      final f = received[i];
      received[i] = HelpFile(name: f.name, fetched: f.fetched, id: f.id, stopped: true);
    } else if (t != null) {
      received.add(HelpFile(name: t.name, fetched: !t.incoming, id: id, stopped: true));
    }
    notifyListeners();
  }

  /// Opens a file the helper sent.
  Future<bool> open(HelpFile f) async => f.uri != null && await HelpDevice.openFile(f.uri!, f.name);

  void _clearFiles() {
    final dir = _filesDir;
    if (dir == null) return;
    try {
      final d = Directory(dir);
      if (d.existsSync()) d.deleteSync(recursive: true);
    } on FileSystemException {
      // Gone already, or held: cleared next time.
    }
  }

  /// A message to the helper: sent now, or waiting until someone's
  /// watching. Whether it was taken (not blank, not over).
  bool say(String text) {
    final t = text.trim();
    if (t.isEmpty || _over) return false;
    final ready = watcher != null && stage == HelpStage.watching;
    final id = 'm${_said++}';
    if (ready) _bridge.chat(id, _deviceName, t);
    // A helper whose viewer says Sent (live): Sending until it does. One
    // from before: sent is all there is to say.
    chat.add(ChatMessage(id: id, mine: true, from: _deviceName, text: t, at: DateTime.now(), acked: ready && !chat.live, waiting: !ready));
    notifyListeners();
    return true;
  }

  /// What was written with nobody watching, sent now someone is, in order.
  void _sendWaiting() {
    final waiting = chat.messages.where((m) => m.mine && m.waiting).toList();
    if (waiting.isEmpty) return;
    for (final m in waiting) {
      _bridge.chat(m.id, _deviceName, m.text);
      m.acked = !chat.live;
    }
    chat.sentWaiting();
  }

  /// Whether Periscope isn't what the person is looking at (they're in
  /// another app): what the helper says is put in a notification.
  bool get _away {
    final state = away ?? WidgetsBinding.instance.lifecycleState;
    return state != null && state != AppLifecycleState.resumed;
  }

  /// For tests: the app's state, in place of the binding's.
  @visibleForTesting
  AppLifecycleState? away;

  /// Ends the session: the helper is told, the screen stops being shared.
  /// [byHelper]: they ended it (or it ran out), not the person here.
  Future<void> end({bool byHelper = false}) async {
    if (_over) return;
    _over = true;
    // Ended here: the server's told at once, so the phone leaves the
    // helper's list and the session's end is when it ended (not ten
    // minutes later, when it would give up on the phone). If it can't be
    // told, it gives up as before.
    if (!byHelper) _leaving = _leaveServer();
    endedByHelper = byHelper;
    asking = null;
    watcher = null;
    transfers = const <HelpTransfer>[];
    _shareGrace?.cancel();
    _shareGrace = null;
    // Only a session that started has a Rust side to stop.
    if (_events != null) _bridge.stop();
    await _events?.cancel();
    _events = null;
    await _socket?.close();
    _socket = null;
    if (_device) {
      HelpDevice.listen();
      // Always: nothing's left wanting sound for a later session.
      await HelpDevice.stopSound();
      final left = await HelpDevice.endSession();
      stillAllowed = <String>{
        for (final e in left.entries)
          if (e.value) e.key,
      };
    }
    soundOn = false;
    // What was shared goes (what was sent stays in Downloads).
    _clearFiles();
    _set(HelpStage.ended);
  }

  /// Whether the helper ended it ([end]).
  bool endedByHelper = false;

  Future<void>? _leaving;

  /// DELETE /api/agent, as this device: the help session's over.
  Future<void> _leaveServer() async {
    final id = _deviceId, secret = _secret, base = server;
    if (id == null || secret == null || base == null) return;
    try {
      final request = http.Request('DELETE', Uri.parse('$base/api/agent'))
        ..headers['Authorization'] = 'Bearer $id.$secret';
      await (await _client.send(request).timeout(const Duration(seconds: 10))).stream.drain<void>();
    } on Object {
      // Unreachable: the server gives up on the phone in its own time.
    }
  }

  /// What's still allowed, checked again (back from Settings on the ended
  /// page): a setting turned off leaves the list.
  Future<void> recheckAllowed() async {
    if (!_device || stillAllowed.isEmpty) return;
    final now = await HelpDevice.stillAllowed();
    stillAllowed = <String>{
      for (final e in now.entries)
        if (e.value && stillAllowed.contains(e.key)) e.key,
    };
    notifyListeners();
  }

  @override
  void dispose() {
    chat.dispose();
    unawaited(end());
    // Once the server's been told (or given up on).
    final leaving = _leaving;
    if (leaving == null) {
      _client.close();
    } else {
      unawaited(leaving.whenComplete(_client.close));
    }
    super.dispose();
  }
}

class HelpException implements Exception {
  const HelpException(this.message);
  final String message;
  @override
  String toString() => message;
}
