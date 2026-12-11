// The desktop's chat notification (Linux and Windows, through the Rust side):
// what's shown, and Open and replies reaching the session they're for.
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/platform/chat_alerts.dart';
import 'package:periscope/src/rust/api/chat_notice.dart';

void main() {
  final shown = <ChatNotice>[];
  final cleared = <String?>[];
  setUp(() {
    shown.clear();
    cleared.clear();
    ChatAlerts.desktopOverride = true;
    ChatAlerts.showDesktop = shown.add;
    ChatAlerts.clearDesktop = cleared.add;
  });
  tearDown(() => ChatAlerts.desktopOverride = null);

  test('a message out of sight is a notification with who, what, '
      'the reply box, Send and Open', () async {
    await ChatAlerts.show(
      key: 'h1',
      title: 'Sam',
      text: 'Which printer?',
      unread: 2,
      channelName: 'Chat',
      reply: 'Reply to Sam',
      summary: '2 new messages',
      send: 'Send',
      open: 'Open',
    );
    expect(shown, <ChatNotice>[
      const ChatNotice(
        key: 'h1',
        from: 'Sam',
        text: 'Which printer?',
        unread: 2,
        summary: '2 new messages',
        reply: 'Reply to Sam',
        send: 'Send',
        open: 'Open',
      ),
    ]);
    await ChatAlerts.clear(key: 'h1');
    await ChatAlerts.clear();
    expect(cleared, <String?>['h1', null]);
  });

  test('a reply and Open reach every session, each taking its own', () async {
    final replies = <(String, String)>[];
    final opens = <String>[];
    void reply(String key, String text) => replies.add((key, text));
    void open(String key) => opens.add(key);
    ChatAlerts.listen(reply, open: open);
    ChatAlerts.heard(
      const ChatNoticeEvent.reply(key: 'h1', text: 'On my way'),
    );
    ChatAlerts.heard(const ChatNoticeEvent.open(key: 'h2', token: 'tok'));
    await Future<void>.delayed(Duration.zero);
    expect(replies, <(String, String)>[('h1', 'On my way')]);
    expect(opens, <String>['h2']);
    ChatAlerts.forget(reply, open: open);
    ChatAlerts.heard(const ChatNoticeEvent.open(key: 'h2', token: null));
    await Future<void>.delayed(Duration.zero);
    expect(opens, <String>['h2']);
  });
}
