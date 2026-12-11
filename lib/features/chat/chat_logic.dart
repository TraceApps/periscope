/// What a chat shows, worked out once: the unread count, the line under the
/// last own message (Sending, Sent, Seen), the typing dots, links, the name
/// and time over a message. The web console's web/src/lib/chat.js and the
/// browser viewer's `<chat-logic>` block are the same; all three are held to
/// design/chat-cases.json by their tests.
library;

/// Under the last own message.
enum Delivery { sending, sent, seen }

/// What deliveryState and seenToSend read of a message.
abstract interface class ChatMark {
  String get id;
  bool get mine;
  bool get acked;
}

/// The count on Chat: up to 9, then 9+ ('' for none).
String badgeText(int unread) =>
    unread <= 0 ? '' : (unread > 9 ? '9+' : '$unread');

/// What's said under the last own message, or null. [seen] is the newest id
/// the other side showed (it and everything before it). Without [live] (an
/// agent from before chat_live), only Sending, as before.
Delivery? deliveryState(List<ChatMark> messages, String? seen, bool live) {
  final last = messages.lastIndexWhere((m) => m.mine);
  if (last < 0) return null;
  if (!live) return messages[last].acked ? null : Delivery.sending;
  if (seen != null) {
    final at = messages.indexWhere((m) => m.id == seen);
    if (at >= last) return Delivery.seen;
  }
  return messages[last].acked ? Delivery.sent : Delivery.sending;
}

/// How long the dots stay after the other side's last "typing".
const int typingShownMs = 6000;

/// How often "typing" is said again while typing goes on.
const int typingEveryMs = 3000;

/// Something the other side said about typing, or their message arriving.
enum TypingEvent { on, off, message }

/// Until when the other side's dots show (ms), after [event] at [now].
int typingAfter(int until, TypingEvent event, int now) =>
    event == TypingEvent.on ? now + typingShownMs : 0;

bool typingShown(int until, int now) => now < until;

/// Whether this side has said it's typing, and when it last did.
typedef TypingState = ({bool on, int at});

/// What to tell the other side as the box changes to [text] at [now]: true
/// (typing), false (stopped) or null (nothing), and the state to keep.
({bool? send, TypingState state}) typingToSend(
  TypingState state,
  String text,
  int now,
) {
  if (text.trim().isNotEmpty) {
    if (!state.on || now - state.at >= typingEveryMs) {
      return (send: true, state: (on: true, at: now));
    }
    return (send: null, state: state);
  }
  if (state.on) return (send: false, state: (on: false, at: 0));
  return (send: null, state: state);
}

const String _endings =
    'com|org|net|io|dev|app|edu|gov|co|uk|de|fr|ca|au|me|info|biz|tv|us|eu|nl|xyz|ai|ly|ch|se|no|fi|be|at|it|es|jp|nz|in|br';
final RegExp _link = RegExp(
  r'(?:https?:\/\/|www\.)[^\s<>"]+|(?<![@\w.:/-])(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+(?:' +
      _endings +
      r')(?::\d+)?(?:\/[^\s<>"]*)?(?![\w@-])',
  caseSensitive: false,
);
final RegExp _scheme = RegExp(r'^https?://', caseSensitive: false);

/// A piece of a message: plain text, or a link ([href] the address opened).
typedef ChatPart = ({String text, String? href});

/// [text] cut into plain parts and links: http and https only, so nothing
/// else ever opens.
List<ChatPart> linkParts(String text) {
  final parts = <ChatPart>[];
  var from = 0;
  for (final m in _link.allMatches(text)) {
    var link = m[0]!;
    // Trailing punctuation is the sentence's, and a ) the link didn't open.
    while (link.isNotEmpty) {
      final end = link[link.length - 1];
      if ('.,!?;:\'"'.contains(end)) {
        link = link.substring(0, link.length - 1);
      } else if (end == ')' &&
          '('.allMatches(link).length < ')'.allMatches(link).length) {
        link = link.substring(0, link.length - 1);
      } else {
        break;
      }
    }
    if (link.isEmpty) continue;
    if (m.start > from) {
      parts.add((text: text.substring(from, m.start), href: null));
    }
    parts.add((
      text: link,
      href: _scheme.hasMatch(link) ? link : 'https://$link',
    ));
    from = m.start + link.length;
  }
  if (from < text.length) parts.add((text: text.substring(from), href: null));
  return parts;
}

/// The line over a message: "Jodie, 4:41 PM".
String metaLine(String name, String time) => '$name, $time';

/// Whether a message gets its name and time: a new sender, or 5 minutes on.
bool showMeta(
  ({bool mine, String from, int at})? previous,
  ({bool mine, String from, int at}) message,
) {
  if (previous == null) return true;
  return previous.mine != message.mine ||
      previous.from != message.from ||
      message.at - previous.at >= 300;
}

/// The id to say Seen for (the newest of theirs), or null when it was said.
String? seenToSend(List<ChatMark> messages, String? lastSent) {
  for (var i = messages.length - 1; i >= 0; i--) {
    if (!messages[i].mine) {
      return messages[i].id == lastSent ? null : messages[i].id;
    }
  }
  return null;
}

/// What a message from the other side brings: the chime unless the chat is
/// [open] with its window (and tab, and session) [front], never without
/// [sound]; the system's notification whenever it isn't in [front], so never
/// while the chat's open in front.
({bool chime, bool notify}) chatAlert({
  required bool open,
  required bool front,
  required bool sound,
}) => (chime: sound && !(open && front), notify: !front);
