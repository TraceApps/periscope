import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/platform/help_device.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/help/get_help_screen.dart';
import 'package:periscope/features/help/help_session.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:periscope/features/chat/chat_logic.dart';
import 'package:periscope/src/rust/api/help.dart' as rust;

/// The help session's Rust side, played: records what it's told, and sends
/// what a test pushes on [events].
class _Bridge extends HelpBridge {
  final StreamController<rust.HelpEvent> events = StreamController<rust.HelpEvent>();
  final List<String> calls = <String>[];

  @override
  Future<rust.HelpIdentity> newIdentity() async => const rust.HelpIdentity(text: 'identity', fingerprint: 'AA:BB:CC');

  @override
  Stream<rust.HelpEvent> start(String identity, String about, String filesDir) {
    calls.add('start $about');
    return events.stream;
  }

  @override
  void answer(String answer) => calls.add('answer $answer');

  @override
  void chat(String id, String from, String text) => calls.add('chat $text');

  @override
  void chatSeen(String id) => calls.add('seen $id');

  @override
  void chatTyping(bool on) => calls.add('typing $on');

  @override
  void setAbout(String about) => calls.add('about $about');

  @override
  void stop() => calls.add('stop');

  @override
  void stopTransfer(int id) => calls.add('stop transfer $id');

  @override
  void setFiles(String root, String received, String shared, {required bool writable}) =>
      calls.add('files $root $received ${shared.isEmpty ? '-' : shared} ${writable ? 'rw' : 'ro'}');
}

/// A server with one help link: code 123456789, token TOKEN, made by Jo.
MockClient _server({bool used = false, List<String>? seen}) => MockClient((r) async {
  seen?.add('${r.method} ${r.url.path}${r.method == 'DELETE' ? ' ${r.headers['Authorization']}' : ''}');
  switch ('${r.method} ${r.url.path}') {
    case 'POST /api/help-code':
      final code = (jsonDecode(r.body) as Map)['code'];
      return code == '123456789'
          ? http.Response(jsonEncode(<String, Object?>{'token': 'TOKEN'}), 200)
          : http.Response(jsonEncode(<String, Object?>{'error': "That code isn't right."}), 404);
    case 'GET /api/join/TOKEN':
      return http.Response(
        jsonEncode(<String, Object?>{'help': true, 'inviter': 'Jo', 'usable': !used, 'used': used}),
        200,
      );
    case 'POST /api/enroll':
      return http.Response(jsonEncode(<String, Object?>{'device': 7, 'secret': 's3cret', 'owner': 'Jo'}), 200);
  }
  return http.Response('Not found', 404);
});

/// A session joined and waiting, with [bridge] playing its Rust side.
Future<HelpSession> _waiting(_Bridge bridge, {bool device = false}) async {
  final s = HelpSession(
    client: _server(),
    bridge: bridge,
    deviceSupported: device,
    // A phone's files folder, somewhere a test may write.
    filesDir: device ? Directory.systemTemp.createTempSync('periscope-help').path : null,
    connect: (_, _) => Completer<WebSocket>().future,
  );
  await s.check(address: '192.0.2.4', code: '123456789');
  await s.begin();
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("a helper whose viewer says them gets Sent, Seen and typing both ways; an unsent line waits again", () async {
    final bridge = _Bridge();
    final s = await _waiting(bridge);
    s.away = AppLifecycleState.resumed;
    bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '123 456'));
    await pumpEventQueue();
    await s.answer(allow: true);
    bridge.events.add(const rust.HelpEvent.watching(by: 'Jo', viewOnly: false));
    await pumpEventQueue();
    // Before the helper's viewer has said anything live: sent is all.
    s.say('Hello');
    expect(s.chat.delivery, isNull);
    // Its first ack: from now on Sending, Sent and Seen.
    bridge.events.add(const rust.HelpEvent.chatAck(id: 'm0'));
    await pumpEventQueue();
    expect(s.chat.live, isTrue);
    s.say('Which button?');
    expect(s.chat.delivery, Delivery.sending);
    bridge.events.add(const rust.HelpEvent.chatAck(id: 'm1'));
    await pumpEventQueue();
    expect(s.chat.delivery, Delivery.sent);
    bridge.events.add(const rust.HelpEvent.chatSeen(id: 'm1'));
    await pumpEventQueue();
    expect(s.chat.delivery, Delivery.seen);
    // Theirs while it's on screen: Seen goes back, once.
    bridge.events.add(rust.HelpEvent.chat(id: 'h9', from: 'Jo', text: 'The blue one', at: BigInt.from(1796940000)));
    bridge.events.add(rust.HelpEvent.chat(id: 'h9', from: 'Jo', text: 'The blue one', at: BigInt.from(1796940000)));
    await pumpEventQueue();
    expect(s.chat.messages.where((m) => !m.mine), hasLength(1));
    expect(bridge.calls.where((c) => c.startsWith('seen ')), <String>['seen h9']);
    bridge.events.add(const rust.HelpEvent.chatTyping(typing: true));
    await pumpEventQueue();
    expect(s.chat.theyreTyping, isTrue);
    // The helper dropped just as it went: it waits again, and goes when they're back.
    s.say('Thanks');
    bridge.events.add(const rust.HelpEvent.chatUnsent(id: 'm2'));
    await pumpEventQueue();
    expect(s.chat.lastWaiting, isTrue);
    bridge.events.add(const rust.HelpEvent.watching(viewOnly: false));
    await pumpEventQueue();
    bridge.events.add(const rust.HelpEvent.watching(by: 'Jo', viewOnly: false));
    await pumpEventQueue();
    expect(bridge.calls.where((c) => c == 'chat Thanks'), hasLength(2));
    expect(s.chat.lastWaiting, isFalse);
    await s.end();
  });

  test('a message written before the helper is in waits, then goes', () async {
    final bridge = _Bridge();
    final s = await _waiting(bridge);
    expect(s.say('Hi, I need help with my email'), isTrue);
    expect(s.say('   '), isFalse);
    // Nobody watching: kept, said to be waiting, nothing sent.
    expect(bridge.calls.where((c) => c.startsWith('chat ')), isEmpty);
    expect(s.chat.lastWaiting, isTrue);
    bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '123 456'));
    await pumpEventQueue();
    await s.answer(allow: true);
    bridge.events.add(const rust.HelpEvent.watching(by: 'Jo', viewOnly: false));
    await pumpEventQueue();
    expect(bridge.calls.where((c) => c.startsWith('chat ')), <String>['chat Hi, I need help with my email']);
    expect(s.chat.lastWaiting, isFalse);
    expect(s.lastWatcher, 'Jo');
    // Gone again: what's written waits for them.
    bridge.events.add(const rust.HelpEvent.watching(viewOnly: false));
    await pumpEventQueue();
    s.say('Still there?');
    expect(s.chat.lastWaiting, isTrue);
    expect(bridge.calls.where((c) => c.startsWith('chat ')), hasLength(1));
    await s.end();
  });

  test('a /help link, a join link and the app link all name the server and token', () {
    expect(HelpSession.parseLink('https://remote.example.com/help/AB12C-DE34F'), (server: 'https://remote.example.com', token: 'AB12C-DE34F'));
    expect(HelpSession.parseLink('http://192.0.2.4:28740/join/TOKEN'), (server: 'http://192.0.2.4:28740', token: 'TOKEN'));
    expect(
      HelpSession.parseLink('periscope://help?link=${Uri.encodeComponent('https://s.example.com/periscope/help/T')}'),
      (server: 'https://s.example.com/periscope', token: 'T'),
    );
    expect(HelpSession.parseLink('https://remote.example.com/devices'), isNull);
    expect(HelpSession.parseLink('not a link'), isNull);
  });

  test('a code is nine digits, typed with or without spaces', () {
    expect(HelpSession.digits('123 456 789'), '123456789');
    expect(HelpSession.digits('12345678'), isNull);
  });

  test('the code and server lead to who the link is from', () async {
    final seen = <String>[];
    final s = HelpSession(client: _server(seen: seen), bridge: _Bridge(), deviceSupported: false);
    await s.check(address: '192.0.2.4', code: '123 456 789');
    expect(s.error, isNull);
    expect(s.stage, HelpStage.ready);
    expect(s.inviter, 'Jo');
    expect(s.server, 'https://192.0.2.4');
    expect(seen, <String>['POST /api/help-code', 'GET /api/join/TOKEN']);
  });

  test("a wrong code says the server's why, and a used link says so", () async {
    final wrong = HelpSession(client: _server(), bridge: _Bridge(), deviceSupported: false);
    await wrong.check(address: '192.0.2.4', code: '999999999');
    expect(wrong.stage, HelpStage.start);
    expect(wrong.error, "That code isn't right.");
    final used = HelpSession(client: _server(used: true), bridge: _Bridge(), deviceSupported: false);
    await used.check(address: '192.0.2.4', code: '123456789');
    expect(used.stage, HelpStage.start);
    expect(used.error, contains('Jo'));
  });

  test('joining, being asked, letting the helper in, and ending', () async {
    final bridge = _Bridge();
    final connected = Completer<WebSocket>();
    final s = HelpSession(
      client: _server(),
      bridge: bridge,
      deviceSupported: false,
      connect: (url, headers) {
        expect(url.toString(), 'wss://192.0.2.4/api/agent');
        expect(headers['Authorization'], 'Bearer 7.s3cret');
        return connected.future;
      },
    );
    await s.check(address: '192.0.2.4', code: '123456789');
    await s.begin();
    expect(s.stage, HelpStage.waiting);
    final about = jsonDecode(bridge.calls.single.substring('start '.length)) as Map;
    expect(about['id'], 'android');
    // Control off (no device here): the helper is told it can only watch.
    expect(about['limits'], contains('control'));

    bridge.events.add(const rust.HelpEvent.asking(by: 'Jo (Chrome on Linux)', code: '123 456'));
    await pumpEventQueue();
    expect(s.stage, HelpStage.asking);
    expect(s.asking?.code, '123 456');
    await s.answer(allow: true);
    expect(bridge.calls.last, 'answer yes');

    bridge.events.add(const rust.HelpEvent.watching(by: 'Jo (Chrome on Linux)', viewOnly: false));
    await pumpEventQueue();
    expect(s.stage, HelpStage.watching);
    expect(s.watcher, 'Jo (Chrome on Linux)');

    bridge.events.add(rust.HelpEvent.chat(id: 'h1', from: 'Jo', text: 'Tap Settings', at: BigInt.zero));
    await pumpEventQueue();
    expect(s.chat.messages.single.text, 'Tap Settings');
    s.say('Done');
    expect(bridge.calls.last, 'chat Done');

    bridge.events.add(const rust.HelpEvent.watching(viewOnly: false));
    await pumpEventQueue();
    expect(s.stage, HelpStage.waiting);

    await s.end();
    expect(s.stage, HelpStage.ended);
    expect(bridge.calls, contains('stop'));
    expect(s.endedByHelper, isFalse);
  });

  test('saying no, or only watching, is what the helper is told', () async {
    final bridge = _Bridge();
    final s = HelpSession(client: _server(), bridge: bridge, deviceSupported: false, connect: (_, _) => Completer<WebSocket>().future);
    await s.check(address: '192.0.2.4', code: '123456789');
    await s.begin();
    bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '111 222'));
    await pumpEventQueue();
    await s.answer(allow: false);
    expect(bridge.calls.last, 'answer no');
    expect(s.stage, HelpStage.waiting);
    bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '333 444'));
    await pumpEventQueue();
    await s.answer(allow: true, viewOnly: true);
    expect(bridge.calls.last, 'answer view');
    expect(s.controlOn, isFalse);
    await s.end();
  });

  test("the helper's gestures as the device takes them", () {
    expect(HelpSession.gesture(const rust.HelpEvent.tap(x: 0.5, y: 0.25)), <String, Object?>{'kind': 'tap', 'x': 0.5, 'y': 0.25});
    expect(
      HelpSession.gesture(rust.HelpEvent.swipe(xs: Float64List.fromList(<double>[0.5, 0.5]), ys: Float64List.fromList(<double>[0.8, 0.3]), ms: 200)),
      <String, Object?>{'kind': 'swipe', 'xs': <double>[0.5, 0.5], 'ys': <double>[0.8, 0.3], 'ms': 200},
    );
    expect(HelpSession.gesture(const rust.HelpEvent.key(key: 'back')), <String, Object?>{'kind': 'key', 'key': 'back'});
    expect(HelpSession.gesture(const rust.HelpEvent.text(text: 'Hi')), <String, Object?>{'kind': 'text', 'text': 'Hi'});
  });

  test('refused at the door (401) is the helper ending it; a proxy error is only tried again', () async {
    final ended = HelpSession(
      client: _server(),
      bridge: _Bridge(),
      deviceSupported: false,
      connect: (_, _) async => throw const WebSocketException("Connection to 'https://192.0.2.4:4100/api/agent' was not upgraded to websocket", 401),
    );
    await ended.check(address: '192.0.2.4', code: '123456789');
    await ended.begin();
    await pumpEventQueue();
    expect(ended.stage, HelpStage.ended);
    expect(ended.endedByHelper, isTrue);

    // Port 4100 in the address, a 502: not the end.
    final retried = HelpSession(
      client: _server(),
      bridge: _Bridge(),
      deviceSupported: false,
      connect: (_, _) async => throw const WebSocketException("Connection to 'https://192.0.2.4:4100/api/agent' was not upgraded to websocket", 502),
    );
    await retried.check(address: '192.0.2.4:4100', code: '123456789');
    await retried.begin();
    await pumpEventQueue();
    expect(retried.stage, HelpStage.waiting);
    await retried.end();
  });

  test('a question the helper gave up on is gone, and answering it does nothing', () async {
    final bridge = _Bridge();
    final s = await _waiting(bridge);
    bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '111 222'));
    await pumpEventQueue();
    bridge.events.add(const rust.HelpEvent.watching(viewOnly: false));
    await pumpEventQueue();
    expect(s.asking, isNull);
    expect(s.stage, HelpStage.waiting);
    await s.answer(allow: true, code: '111 222');
    expect(bridge.calls.where((c) => c.startsWith('answer')), isEmpty);

    // Another asks: only the answer to that one counts.
    bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '333 444'));
    await pumpEventQueue();
    await s.answer(allow: true, code: '111 222');
    expect(bridge.calls.where((c) => c.startsWith('answer')), isEmpty);
    await s.answer(allow: true, code: '333 444');
    expect(bridge.calls.last, 'answer yes');
    await s.end();
  });

  test('with a files folder, the helper is told files work; what they send is listed; it all goes at the end', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-help-files');
    File('${dir.path}/stale').writeAsStringSync('from before');
    final bridge = _Bridge();
    final s = HelpSession(client: _server(), bridge: bridge, deviceSupported: false, filesDir: dir.path, connect: (_, _) => Completer<WebSocket>().future);
    await s.check(address: '192.0.2.4', code: '123456789');
    await s.begin();
    // Cleared of what a session before left.
    expect(File('${dir.path}/stale').existsSync(), isFalse);
    final about = jsonDecode(bridge.calls.single.substring('start '.length)) as Map;
    expect(about['files'], isTrue);
    expect(about['limits'], isNot(contains('files')));
    bridge.events.add(rust.HelpEvent.received(path: '${dir.path}/Received/report.pdf'));
    await pumpEventQueue();
    expect(s.received.single.name, 'report.pdf');
    // Not shared until someone's watching, and never with a helper only watching.
    expect(s.canShareFiles, isFalse);
    bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '123 456'));
    await pumpEventQueue();
    await s.answer(allow: true, viewOnly: true);
    bridge.events.add(const rust.HelpEvent.watching(by: 'Jo', viewOnly: true));
    await pumpEventQueue();
    expect(s.canShareFiles, isFalse);
    Directory('${dir.path}/Shared').createSync(recursive: true);
    await s.end();
    expect(dir.existsSync(), isFalse);
  });

  test('files on their way are listed with how far they have come; the person can stop one, and the list says so', () async {
    final bridge = _Bridge();
    final s = HelpSession(client: _server(), bridge: bridge, deviceSupported: false, filesDir: Directory.systemTemp.createTempSync('periscope-help-going').path, connect: (_, _) => Completer<WebSocket>().future);
    await s.check(address: '192.0.2.4', code: '123456789');
    await s.begin();
    rust.HelpTransfer going(int id, String path, {required bool incoming, int done = 0, int size = 100}) =>
        rust.HelpTransfer(id: id, path: path, incoming: incoming, done: done, size: size);
    bridge.events.add(const rust.HelpEvent.fetched(id: 4, path: '/x/Shared/photo.jpg'));
    bridge.events.add(rust.HelpEvent.transfers(transfers: <rust.HelpTransfer>[
      going(4, '/x/Shared/photo.jpg', incoming: false, done: 40),
      going(5, '/x/Received/report.pdf', incoming: true, done: 10, size: -1),
    ]));
    await pumpEventQueue();
    expect(s.transfers.map((t) => (t.id, t.name, t.incoming, t.done, t.size)), <(int, String, bool, int, int?)>[
      (4, 'photo.jpg', false, 40, 100),
      (5, 'report.pdf', true, 10, null),
    ]);
    // The fetch is in the list from its start; its transfer found by id.
    expect(s.transfer(s.received.single.id)?.done, 40);

    s.stopTransfer(4);
    s.stopTransfer(5);
    expect(bridge.calls.where((c) => c.startsWith('stop transfer')), <String>['stop transfer 4', 'stop transfer 5']);
    // Said once the phone's side has stopped them.
    expect(s.received.single.stopped, isFalse);
    bridge.events.add(const rust.HelpEvent.transferStopped(id: 4));
    bridge.events.add(const rust.HelpEvent.transferStopped(id: 5));
    bridge.events.add(const rust.HelpEvent.transfers(transfers: <rust.HelpTransfer>[]));
    await pumpEventQueue();
    expect(s.transfers, isEmpty);
    expect(s.received.map((f) => (f.name, f.fetched, f.stopped)), <(String, bool, bool)>[('photo.jpg', true, true), ('report.pdf', false, true)]);
    // Already over: nothing to tell.
    s.stopTransfer(4);
    expect(bridge.calls.where((c) => c.startsWith('stop transfer')), hasLength(2));

    // Stop tapped as it ended: it ended whole, and says so.
    bridge.events.add(const rust.HelpEvent.fetched(id: 6, path: '/x/Shared/whole.jpg'));
    bridge.events.add(rust.HelpEvent.transfers(transfers: <rust.HelpTransfer>[going(6, '/x/Shared/whole.jpg', incoming: false, done: 99)]));
    await pumpEventQueue();
    s.stopTransfer(6);
    bridge.events.add(const rust.HelpEvent.transfers(transfers: <rust.HelpTransfer>[]));
    await pumpEventQueue();
    expect(s.received.last.stopped, isFalse);
    await s.end();
  });

  test('without one (not a phone), files are a limit', () async {
    final bridge = _Bridge();
    await _waiting(bridge);
    final about = jsonDecode(bridge.calls.single.substring('start '.length)) as Map;
    expect(about['files'], isFalse);
    expect(about['limits'], contains('files'));
  });

  group('on the phone', () {
    final calls = <String>[];
    var onCall = false;
    var overlay = false;
    setUp(() {
      calls.clear();
      onCall = false;
      overlay = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(HelpDevice.channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'device' => <String, Object?>{'model': 'Pixel 9', 'manufacturer': 'Google', 'release': '16', 'sdk': 36, 'width': 1080, 'height': 2400},
          'controlEnabled' => !onCall,
          'callBlocksControl' => onCall,
          'canPoint' => !onCall || overlay,
          'startCapture' || 'gesture' || 'startSound' => true,
          _ => null,
        };
      });
    });
    var micAllowed = true;
    const permissions = MethodChannel('app.periscope/permissions');
    setUp(() {
      micAllowed = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(permissions, (call) async => micAllowed);
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(HelpDevice.channel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(permissions, null);
    });

    test("sound is off until the person shares it, asks for the permission, says so when it isn't given, and stops at the end", () async {
      final bridge = _Bridge();
      final s = await _waiting(bridge, device: true);
      expect(s.canShareSound, isFalse);
      bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '123 456'));
      await pumpEventQueue();
      await s.answer(allow: true);
      bridge.events.add(const rust.HelpEvent.watching(by: 'Jo', viewOnly: false));
      await pumpEventQueue();
      expect(s.canShareSound, isTrue);
      expect(s.soundOn, isFalse);
      micAllowed = false;
      await s.setSound(true);
      expect(s.soundOn, isFalse);
      expect(s.soundDenied, isTrue);
      expect(calls, isNot(contains('startSound')));
      micAllowed = true;
      await s.setSound(true);
      expect(s.soundOn, isTrue);
      expect(s.soundDenied, isFalse);
      await s.end();
      expect(calls, contains('stopSound'));
      expect(s.soundOn, isFalse);
    });

    test('notifications are asked for on the way in, the session is kept from Start, and the helper reaches the person in another app', () async {
      final bridge = _Bridge();
      final s = await _waiting(bridge, device: true);
      expect(calls.indexOf('askNotifications'), lessThan(calls.indexOf('keepSession')));
      // Not allowed (the mock says nothing): the page says where Stop is.
      expect(s.notificationsOff, isTrue);
      // In Periscope: nothing in the notifications.
      s.away = AppLifecycleState.resumed;
      bridge.events.add(rust.HelpEvent.chat(id: 'h2', from: 'Jo', text: 'tap the blue button', at: BigInt.zero));
      await pumpEventQueue();
      expect(calls, isNot(contains('alert')));
      // In another app: the chat, and a question when they're back.
      s.away = AppLifecycleState.paused;
      bridge.events.add(rust.HelpEvent.chat(id: 'h3', from: 'Jo', text: 'tap the blue button', at: BigInt.zero));
      bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '123 456'));
      await pumpEventQueue();
      expect(calls.where((c) => c == 'alert'), hasLength(2));
      // A reply typed in the notification goes to the helper.
      await s.answer(allow: true);
      bridge.events.add(const rust.HelpEvent.watching(by: 'Jo', viewOnly: false));
      await pumpEventQueue();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        HelpDevice.channel.name,
        HelpDevice.channel.codec.encodeMethodCall(const MethodCall('chatReply', 'done')),
        (_) {},
      );
      expect(bridge.calls, contains('chat done'));
      await s.end();
    });

    test('at the end, control turns off, and what Android keeps allowed is listed; the server is told at once', () async {
      final seen = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(HelpDevice.channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'device' => <String, Object?>{'model': 'Pixel 9', 'manufacturer': 'Google', 'release': '16', 'sdk': 36, 'width': 1080, 'height': 2400},
          'askNotifications' => true,
          'endSession' => <String, bool>{'allFiles': true, 'overlay': false},
          'stillAllowed' => <String, bool>{'control': false, 'allFiles': false, 'overlay': false},
          _ => null,
        };
      });
      final s = HelpSession(
        client: _server(seen: seen),
        bridge: _Bridge(),
        deviceSupported: true,
        filesDir: Directory.systemTemp.createTempSync('periscope-help').path,
        connect: (_, _) => Completer<WebSocket>().future,
      );
      await s.check(address: '192.0.2.4', code: '123456789');
      await s.begin();
      expect(s.notificationsOff, isFalse);
      await s.end();
      await pumpEventQueue();
      expect(calls, contains('endSession'));
      expect(calls, isNot(contains('stopCapture')));
      expect(s.stillAllowed, <String>{'allFiles'});
      expect(seen, contains('DELETE /api/agent Bearer 7.s3cret'));
      // Turned off in Settings, and back: the list follows.
      await s.recheckAllowed();
      expect(s.stillAllowed, isEmpty);
    });

    test("ended by the helper, the server isn't told again", () async {
      final seen = <String>[];
      final server = _server(seen: seen);
      final s = HelpSession(
        client: server,
        bridge: _Bridge(),
        deviceSupported: true,
        filesDir: Directory.systemTemp.createTempSync('periscope-help').path,
        connect: (_, _) => Completer<WebSocket>().future,
      );
      await s.check(address: '192.0.2.4', code: '123456789');
      await s.begin();
      await s.end(byHelper: true);
      await pumpEventQueue();
      expect(seen.where((e) => e.startsWith('DELETE')), isEmpty);
    });

    test("pointing shows only where it can; the helper is told when it can't", () async {
      onCall = true; // control off, so no service to draw it
      final bridge = _Bridge();
      final s = await _waiting(bridge, device: true);
      var about = jsonDecode(bridge.calls.first.substring('start '.length)) as Map;
      expect(about['limits'], containsAll(<String>['control', 'point']));
      bridge.events.add(const rust.HelpEvent.point(x: 0.5, y: 0.5));
      await pumpEventQueue();
      expect(calls, isNot(contains('point')));
      // Display Over Other Apps allowed, back in the app: told, and shown.
      overlay = true;
      await s.refreshControl();
      about = jsonDecode(bridge.calls.last.substring('about '.length)) as Map;
      expect(about['limits'], isNot(contains('point')));
      bridge.events.add(const rust.HelpEvent.point(x: 0.5, y: 0.5));
      await pumpEventQueue();
      expect(calls, contains('point'));
      await s.end();
    });

    test("drawing shows where pointing does, said in the About, with who's drawing; never a gesture", () async {
      onCall = true;
      final args = <Object?>[];
      final bridge = _Bridge();
      final s = await _waiting(bridge, device: true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(HelpDevice.channel, (call) async {
        calls.add(call.method);
        if (call.method == 'draw') args.add(call.arguments);
        return switch (call.method) {
          'controlEnabled' => !onCall,
          'canPoint' => !onCall || overlay,
          _ => null,
        };
      });
      var about = jsonDecode(bridge.calls.first.substring('start '.length)) as Map;
      expect((about['draws'], about['draws_in_picture']), (false, true));
      const stroke = '{"s":1,"t":"pen","c":"#5fb4ff","w":40,"p":[100,100],"from":"k1","name":"Sam"}';
      bridge.events.add(const rust.HelpEvent.draw(json: stroke));
      await pumpEventQueue();
      expect(calls, isNot(contains('draw')));
      overlay = true;
      await s.refreshControl();
      about = jsonDecode(bridge.calls.last.substring('about '.length)) as Map;
      expect(about['draws'], isTrue);
      bridge.events.add(const rust.HelpEvent.draw(json: stroke));
      await pumpEventQueue();
      expect(args.single, <String, Object?>{'json': stroke, 'pill': 'Sam is drawing'});
      expect(calls, isNot(contains('gesture')));
      await s.end();
    });

    test("who's drawing: the stroke's name, else the one watching", () {
      expect(HelpSession.drawerName('{"name":" Sam "}', 'Jay'), 'Sam');
      expect(HelpSession.drawerName('{"s":1}', 'Jay'), 'Jay');
      expect(HelpSession.drawerName('nope', null), '');
      expect(HelpSession.drawerName('{"name":"Sam Rivera (Chrome on Linux)"}', null), 'Sam Rivera');
      expect(HelpSession.drawerName('{"s":1}', 'Jay (Periscope on Android)'), 'Jay');
    });

    test('the phone is shared only as the person chooses, after All files access, and what the helper fetches is listed', () async {
      var storage = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(HelpDevice.channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'device' => <String, Object?>{'model': 'Pixel 9', 'sdk': 36},
          'storageAccess' => storage,
          'askStorage' => false,
          'storagePaths' => <String, String>{'root': '/storage/emulated/0', 'downloads': '/storage/emulated/0/Download'},
          'scanFile' => 'content://media/external/downloads/7',
          _ => null,
        };
      });
      final bridge = _Bridge();
      final s = await _waiting(bridge, device: true);
      expect(s.canChooseFiles, isTrue);
      await s.setFilesScope(HelpFilesScope.browse);
      // Not until Android gives it: asked, and waiting.
      expect(calls, contains('askStorage'));
      expect(s.filesScope, HelpFilesScope.picked);
      expect(s.storageWanted, HelpFilesScope.browse);
      expect(bridge.calls.where((c) => c.startsWith('files')), isEmpty);
      storage = true;
      await s.refreshControl();
      expect(s.filesScope, HelpFilesScope.browse);
      expect(s.storageWanted, isNull);
      expect(bridge.calls.last, 'files /storage/emulated/0 /storage/emulated/0/Download - ro');
      await s.setFilesScope(HelpFilesScope.change);
      expect(bridge.calls.last, 'files /storage/emulated/0 /storage/emulated/0/Download - rw');
      // Sent into the storage: made known there, not copied again.
      bridge.events.add(const rust.HelpEvent.received(path: '/storage/emulated/0/Download/a.pdf'));
      bridge.events.add(const rust.HelpEvent.fetched(id: 3, path: '/storage/emulated/0/DCIM/photo.jpg'));
      await pumpEventQueue();
      expect(calls, contains('scanFile'));
      expect(calls, isNot(contains('saveDownload')));
      expect(s.received.map((f) => (f.name, f.fetched)), <(String, bool)>[('a.pdf', false), ('photo.jpg', true)]);
      // Back to only what they pick.
      await s.setFilesScope(HelpFilesScope.picked);
      expect(bridge.calls.last, matches(RegExp(r'^files .*periscope-help.* .*/Received .*/Shared ro$')));
      await s.end();
    });

    test("on a call, control off says why; hung up, it's checked again", () async {
      onCall = true;
      final s = await _waiting(_Bridge(), device: true);
      await s.refreshControl();
      expect(s.callBlocksControl, isTrue);
      expect(s.controlOn, isFalse);
      onCall = false;
      await s.refreshControl();
      expect(s.callBlocksControl, isFalse);
      expect(s.controlOn, isTrue);
      await s.end();
    });

    test("let in only to watch stays so, back from Android's prompt, and taps aren't carried out", () async {
      final bridge = _Bridge();
      final s = await _waiting(bridge, device: true);
      expect(s.controlOn, isTrue);
      bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '123 456'));
      await pumpEventQueue();
      await s.answer(allow: true, viewOnly: true);
      expect(bridge.calls.last, 'answer view');
      // The app resumes after the capture prompt.
      await s.refreshControl();
      expect(s.viewOnly, isTrue);
      expect(s.canControl, isFalse);
      bridge.events.add(const rust.HelpEvent.watching(by: 'Jo', viewOnly: true));
      bridge.events.add(const rust.HelpEvent.tap(x: 0.5, y: 0.5));
      await pumpEventQueue();
      expect(calls, isNot(contains('gesture')));
      await s.end();
    });

    test('a storage choice waiting on All files access can be taken back', () async {
      var storage = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(HelpDevice.channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'device' => <String, Object?>{'model': 'Pixel 9', 'sdk': 36},
          'storageAccess' => storage,
          'askStorage' => false,
          'storagePaths' => <String, String>{'root': '/storage/emulated/0', 'downloads': '/storage/emulated/0/Download'},
          _ => null,
        };
      });
      final bridge = _Bridge();
      final s = await _waiting(bridge, device: true);
      await s.setFilesScope(HelpFilesScope.browse);
      expect(s.storageWanted, HelpFilesScope.browse);
      // Changed their mind before granting it.
      await s.setFilesScope(HelpFilesScope.picked);
      expect(s.storageWanted, isNull);
      // Granted later anyway: what they chose last stays.
      storage = true;
      await s.refreshControl();
      expect(s.filesScope, HelpFilesScope.picked);
      await s.end();
    });

    test('ended while Android asks to share the screen: the share stops as it starts', () async {
      final asked = Completer<bool>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(HelpDevice.channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'device' => <String, Object?>{'model': 'Pixel 9', 'sdk': 36},
          'startCapture' => asked.future,
          _ => null,
        };
      });
      final bridge = _Bridge();
      final s = await _waiting(bridge, device: true);
      bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '123 456'));
      await pumpEventQueue();
      final answering = s.answer(allow: true);
      await pumpEventQueue();
      // The helper ends it while the person still has Android's prompt.
      await s.end(byHelper: true);
      final before = calls.length;
      // Then they tap Start Now.
      asked.complete(true);
      await answering;
      await pumpEventQueue();
      expect(calls.sublist(before), contains('stopCapture'));
      expect(bridge.calls, isNot(contains('answer yes')));
    });

    test('a helper let straight back in is shown as they were: watching only, or with control', () async {
      final bridge = _Bridge();
      final s = await _waiting(bridge, device: true);
      bridge.events.add(const rust.HelpEvent.watching(by: 'Jo', viewOnly: true));
      await pumpEventQueue();
      expect(s.viewOnly, isTrue);
      bridge.events.add(const rust.HelpEvent.watching(viewOnly: false));
      bridge.events.add(const rust.HelpEvent.watching(by: 'Jo', viewOnly: false));
      await pumpEventQueue();
      expect(s.viewOnly, isFalse);
      await s.end();
    });

    test('a helper whose connection dropped and came straight back is not asked about again', () {
      fakeAsync((async) {
        final bridge = _Bridge();
        late HelpSession s;
        _waiting(bridge, device: true).then((v) => s = v);
        async.flushMicrotasks();
        bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '123 456'));
        async.flushMicrotasks();
        s.answer(allow: true);
        async.flushMicrotasks();
        bridge.events.add(const rust.HelpEvent.watching(by: 'Jo', viewOnly: false));
        async.flushMicrotasks();
        // Dropped, then back within the moment: still shared.
        bridge.events.add(const rust.HelpEvent.watching(viewOnly: false));
        async.elapse(const Duration(seconds: 10));
        expect(calls, isNot(contains('stopCapture')));
        bridge.events.add(const rust.HelpEvent.watching(by: 'Jo', viewOnly: false));
        async.elapse(const Duration(minutes: 1));
        expect(calls, isNot(contains('stopCapture')));
        expect(s.stage, HelpStage.watching);
        // Gone for good: sharing stops.
        bridge.events.add(const rust.HelpEvent.watching(viewOnly: false));
        async.elapse(const Duration(seconds: 31));
        expect(calls, contains('stopCapture'));
        s.end();
        async.flushMicrotasks();
      });
    });
  });

  testWidgets('the question closes when they give up, and a new one shows its own code', (t) async {
    // The waiting screen's sonar never settles: time passed instead.
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    final bridge = _Bridge();
    // Joined with time pumped (the fake server's answers come on timers).
    HelpSession? joined;
    unawaited(_waiting(bridge).then((v) => joined = v));
    for (var i = 0; i < 40 && joined == null; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    final s = joined!;
    await t.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildTheme(Brightness.dark),
      home: GetHelpScreen(session: s),
    ));
    bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '111 222'));
    await settle();
    expect(find.text('111 222'), findsOneWidget);
    bridge.events.add(const rust.HelpEvent.watching(viewOnly: false));
    await settle();
    expect(find.text('111 222'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);

    bridge.events.add(const rust.HelpEvent.asking(by: 'Jo', code: '333 444'));
    await settle();
    // Replaced while asked: the old question goes and the new one shows.
    bridge.events.add(const rust.HelpEvent.watching(viewOnly: false));
    bridge.events.add(const rust.HelpEvent.asking(by: 'Sam', code: '555 666'));
    await settle();
    expect(find.text('333 444'), findsNothing);
    expect(find.text('555 666'), findsOneWidget);
    await t.tap(find.text(t.element(find.byType(GetHelpScreen)).l10n.getHelpAllow));
    await settle();
    expect(bridge.calls.last, 'answer yes');
    unawaited(s.end());
    await settle();
    await t.pumpWidget(const SizedBox());
  });
}
