import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/ps_icons.g.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/toast.dart';
import '../../l10n/l10n.dart';
import 'chat_logic.dart';

/// One chat message: from here ([mine]) or from the other side. [acked]
/// once the other side said it got there; [waiting] while there's nobody
/// to send it to yet (a help screen before a helper's in).
class ChatMessage implements ChatMark {
  ChatMessage({
    required this.id,
    required this.mine,
    required this.from,
    required this.text,
    required this.at,
    this.acked = false,
    this.waiting = false,
  });

  @override
  final String id;
  @override
  final bool mine;
  final String from;
  final String text;
  final DateTime at;
  @override
  bool acked;
  bool waiting;
}

/// One conversation as every chat in the app keeps it (a session's, Get
/// Help's): the messages, the other side's typing and Seen, the unread
/// count, and what to tell the other side ([onTyping], [onSeen]) when
/// [live] (an agent or help host that takes them; see chat_logic.dart).
class ChatController extends ChangeNotifier {
  ChatController({this.onTyping, this.onSeen, int Function()? clock})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  void Function(bool typing)? onTyping;
  void Function(String id)? onSeen;
  final int Function() _clock;

  final List<ChatMessage> messages = <ChatMessage>[];

  /// The newest of this side's messages the other side has shown.
  String? seenByThem;
  String? _seenSaid;
  int _typingUntil = 0;
  Timer? _typingTimer;
  TypingState _typing = (on: false, at: 0);
  bool _shown = false;
  bool _disposed = false;

  /// Unread messages from the other side, while the chat isn't in sight.
  int unread = 0;

  bool _live = false;

  /// The other side takes and sends Sent, Seen and typing.
  bool get live => _live;
  set live(bool on) {
    if (_live == on) return;
    _live = on;
    if (on && _shown) _saySeen();
    _changed();
  }

  /// Whether the chat is on screen in a window that's in front.
  bool get shown => _shown;

  /// The chat is on screen, in front (or not): what's there is Seen.
  set shown(bool on) {
    if (_shown == on) return;
    _shown = on;
    if (on) {
      unread = 0;
      _saySeen();
    }
    _changed();
  }

  bool get theyreTyping => _live && typingShown(_typingUntil, _clock());

  Delivery? get delivery => deliveryState(messages, seenByThem, _live);

  /// Whether this side's last message is still waiting for someone.
  bool get lastWaiting {
    for (var i = messages.length - 1; i >= 0; i--) {
      if (messages[i].mine) return messages[i].waiting;
    }
    return false;
  }

  bool has(String id, {required bool mine}) =>
      messages.any((m) => m.mine == mine && m.id == id);

  /// A message, either side's. Theirs ends their typing, counts as unread
  /// while the chat isn't in sight, and is Seen at once when it is.
  void add(ChatMessage m) {
    messages.add(m);
    if (!m.mine) {
      _typingUntil = typingAfter(_typingUntil, TypingEvent.message, _clock());
      if (_shown) {
        _saySeen();
      } else {
        unread++;
      }
    }
    _changed();
  }

  void acked(String id) {
    for (final m in messages) {
      if (m.mine && m.id == id) m.acked = true;
    }
    _changed();
  }

  /// The other side showed this side's message [id] and all before it.
  void seen(String id) {
    seenByThem = id;
    _changed();
  }

  /// The other side is typing, or stopped.
  void typing(bool on) {
    final now = _clock();
    _typingUntil = typingAfter(
      _typingUntil,
      on ? TypingEvent.on : TypingEvent.off,
      now,
    );
    _typingTimer?.cancel();
    if (on) {
      _typingTimer = Timer(
        Duration(milliseconds: _typingUntil - now),
        _changed,
      );
    }
    _changed();
  }

  /// This side's box changed to [text]: typing said at most every 3 s,
  /// stopped once it's empty.
  void input(String text) {
    final r = typingToSend(_typing, text, _clock());
    _typing = r.state;
    if (_live && r.send != null) onTyping?.call(r.send!);
  }

  /// Waiting messages went (a helper came in): Sending from here on.
  void sentWaiting() {
    for (final m in messages) {
      m.waiting = false;
    }
    _changed();
  }

  void _saySeen() {
    if (!_live) return;
    final id = seenToSend(messages, _seenSaid);
    if (id == null) return;
    _seenSaid = id;
    onSeen?.call(id);
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _typingTimer?.cancel();
    super.dispose();
  }
}

/// A message's time as the device says times ("4:41 PM", "16:41").
String chatTime(BuildContext context, DateTime at) =>
    TimeOfDay.fromDateTime(at).format(context);

/// Opens [href] (http or https only, from linkParts) in the system browser.
Future<void> openChatLink(String href) async {
  final uri = Uri.tryParse(href);
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// The conversation: names and times over each run of messages, bubbles,
/// the line under this side's last message (Sending, Sent, Seen, or
/// [waiting] while it waits for someone), and the other side's typing dots.
/// [empty] before there's a message.
class ChatThread extends StatefulWidget {
  const ChatThread({
    required this.controller,
    required this.empty,
    required this.waiting,
    this.padding = const EdgeInsets.fromLTRB(Tk.s3, Tk.s3, Tk.s3, Tk.s2),
    this.shrinkWrap = false,
    super.key,
  });

  final ChatController controller;
  final String empty;

  /// What's said under a message still waiting ("Waiting for someone to
  /// join").
  final String waiting;
  final EdgeInsets padding;

  /// Sized to the messages (inside a page that scrolls), not the room.
  final bool shrinkWrap;

  @override
  State<ChatThread> createState() => _ChatThreadState();
}

class _ChatThreadState extends State<ChatThread> {
  final ScrollController _scroll = ScrollController();
  late int _heard = widget.controller.messages.length;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(jump: true));
  }

  @override
  void didUpdateWidget(ChatThread old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final atEnd =
        !_scroll.hasClients ||
        _scroll.position.maxScrollExtent - _scroll.offset < 48;
    _announce();
    setState(() {});
    if (atEnd) _toEnd();
  }

  /// Their message is read out as it arrives (the viewer's list is
  /// aria-live); this side's own aren't.
  void _announce() {
    final all = widget.controller.messages;
    for (final m in all.skip(_heard.clamp(0, all.length))) {
      if (!m.mine) {
        unawaited(
          SemanticsService.sendAnnouncement(
            View.of(context),
            '${m.from}: ${m.text}',
            Directionality.of(context),
          ),
        );
      }
    }
    _heard = all.length;
  }

  void _toEnd({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (jump || MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(end);
      } else {
        unawaited(_scroll.animateTo(end, duration: Tk.quick, curve: Tk.ease));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final chat = widget.controller;
    final all = chat.messages;
    if (all.isEmpty && !chat.theyreTyping) {
      final hint = Text(
        widget.empty,
        textAlign: TextAlign.center,
        style: t.bodyMedium?.copyWith(color: c.textSecondary),
      );
      return widget.shrinkWrap
          ? Padding(padding: widget.padding, child: hint)
          : Center(
              child: Padding(padding: const EdgeInsets.all(Tk.s5), child: hint),
            );
    }
    final lastMine = all.lastIndexWhere((m) => m.mine);
    final delivery = chat.delivery;
    final under = lastMine < 0
        ? null
        : chat.lastWaiting
        ? widget.waiting
        : switch (delivery) {
            Delivery.sending => l.sessionChatSending,
            Delivery.sent => l.chatSent,
            Delivery.seen => l.chatSeen,
            null => null,
          };
    final meta = t.labelSmall?.copyWith(
      color: c.textFaint,
      fontSize: 12,
      height: 16 / 12,
      fontWeight: FontWeight.w400,
    );
    final rows = <Widget>[];
    for (var i = 0; i < all.length; i++) {
      final m = all[i];
      final prev = i == 0 ? null : all[i - 1];
      ({bool mine, String from, int at}) key(ChatMessage x) => (
        mine: x.mine,
        from: x.from,
        at: x.at.millisecondsSinceEpoch ~/ 1000,
      );
      final align = m.mine ? Alignment.centerRight : Alignment.centerLeft;
      if (showMeta(prev == null ? null : key(prev), key(m))) {
        rows.add(
          Align(
            alignment: align,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                Tk.s1,
                i == 0 ? 0 : Tk.s3,
                Tk.s1,
                Tk.s1,
              ),
              child: Text(
                metaLine(
                  m.mine ? l.sessionChatYou : m.from,
                  chatTime(context, m.at),
                ),
                style: meta,
              ),
            ),
          ),
        );
      } else {
        rows.add(const SizedBox(height: Tk.s1));
      }
      rows.add(Align(alignment: align, child: ChatBubble(message: m)));
      if (i == lastMine && under != null) {
        rows.add(
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s1, Tk.s1, Tk.s1, 0),
              child: Text(
                under,
                key: const ValueKey<String>('chat-delivery'),
                style: meta?.copyWith(
                  color: !chat.lastWaiting && delivery == Delivery.seen
                      ? c.reachable
                      : c.textFaint,
                ),
              ),
            ),
          ),
        );
      }
    }
    if (chat.theyreTyping) {
      final theirs = all.where((m) => !m.mine);
      final from = theirs.isEmpty ? '' : theirs.last.from;
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: Tk.s2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              label: from.isEmpty ? null : l.chatTyping(from),
              child: const TypingDots(),
            ),
          ),
        ),
      );
    }
    // The bubbles' widest: most of the panel, as the design has it.
    return LayoutBuilder(
      builder: (context, box) => _BubbleWidth(
        width: box.maxWidth.isFinite ? box.maxWidth * 0.82 : 320,
        child: ListView(
          controller: _scroll,
          shrinkWrap: widget.shrinkWrap,
          physics: widget.shrinkWrap
              ? const NeverScrollableScrollPhysics()
              : null,
          padding: widget.padding,
          children: rows,
        ),
      ),
    );
  }
}

/// How wide a bubble may grow, from the thread's width.
class _BubbleWidth extends InheritedWidget {
  const _BubbleWidth({required this.width, required super.child});

  final double width;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BubbleWidth>()?.width ?? 320;

  @override
  bool updateShouldNotify(_BubbleWidth old) => old.width != width;
}

/// A message's bubble: links in it open in the browser (their address in
/// full, as typed), and a long press or right click copies its text.
class ChatBubble extends StatefulWidget {
  const ChatBubble({required this.message, super.key});

  final ChatMessage message;

  @override
  State<ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<ChatBubble> {
  final List<TapGestureRecognizer> _taps = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final r in _taps) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _menu(Offset at) async {
    final l = context.l10n;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final copy = await showMenu<bool>(
      context: context,
      popUpAnimationStyle: AnimationStyle.noAnimation,
      position: RelativeRect.fromRect(
        at & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<bool>>[
        PopupMenuItem<bool>(
          value: true,
          child: Row(
            children: <Widget>[
              const Icon(PsIcons.copy, size: 18),
              const SizedBox(width: Tk.s3),
              Text(l.chatCopy),
            ],
          ),
        ),
      ],
    );
    if (copy != true || !mounted) return;
    await Clipboard.setData(ClipboardData(text: widget.message.text));
    if (mounted) showToast(context, l.chatCopied);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final m = widget.message;
    for (final r in _taps) {
      r.dispose();
    }
    _taps.clear();
    final style = t.bodyMedium?.copyWith(
      fontSize: 14,
      height: 20 / 14,
      color: c.textPrimary,
    );
    TapGestureRecognizer tap(String href) {
      final r = TapGestureRecognizer()
        ..onTap = () => unawaited(openChatLink(href));
      _taps.add(r);
      return r;
    }

    final spans = <InlineSpan>[
      for (final p in linkParts(m.text))
        if (p.href == null)
          TextSpan(text: p.text)
        else
          TextSpan(
            text: p.text,
            style: TextStyle(
              color: c.accent,
              decoration: TextDecoration.underline,
              decorationColor: c.accent,
            ),
            mouseCursor: SystemMouseCursors.click,
            recognizer: tap(p.href!),
          ),
    ];
    const tail = Radius.circular(6);
    const round = Radius.circular(16);
    return GestureDetector(
      onLongPressStart: (d) => unawaited(_menu(d.globalPosition)),
      onSecondaryTapUp: (d) => unawaited(_menu(d.globalPosition)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: _BubbleWidth.of(context)),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: m.mine ? c.accentMuted : c.surfaceHigh,
            borderRadius: BorderRadius.only(
              topLeft: round,
              topRight: round,
              bottomLeft: m.mine ? round : tail,
              bottomRight: m.mine ? tail : round,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Tk.s3,
              vertical: Tk.s2,
            ),
            child: Text.rich(TextSpan(style: style, children: spans)),
          ),
        ),
      ),
    );
  }
}

/// Three dots that rise in turn while the other side types (still, with
/// reduced motion).
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _beat.stop();
    } else if (!_beat.isAnimating) {
      unawaited(_beat.repeat());
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surfaceHigh,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(16),
          topRight: Radius.circular(16),
          bottomRight: Radius.circular(16),
          bottomLeft: Radius.circular(6),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: AnimatedBuilder(
          animation: _beat,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (var i = 0; i < 3; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 4),
                _dot(c, (_beat.value - i * 0.125) % 1),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _dot(PsColors c, double phase) {
    // Up and bright at 30% of the beat, resting from 60%.
    final lift = phase < 0.3
        ? phase / 0.3
        : phase < 0.6
        ? 1 - (phase - 0.3) / 0.3
        : 0.0;
    return Transform.translate(
      offset: Offset(0, -2 * lift),
      child: Opacity(
        opacity: 0.35 + 0.65 * lift,
        child: Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: c.textFaint,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

/// Where a message is written: grows to five lines, Enter sends from a
/// hardware keyboard and Shift+Enter is a new line (a phone's keyboard has
/// the Send button), Escape calls [onEscape]. Tells [controller] as it
/// changes, for typing.
class ChatComposer extends StatefulWidget {
  const ChatComposer({
    required this.controller,
    required this.hint,
    required this.onSend,
    this.onEscape,
    this.enabled = true,
    this.autofocus = false,
    this.text,
    super.key,
  });

  final ChatController controller;
  final String hint;

  /// Whether [text] was taken (sent or queued): the box empties then.
  final bool Function(String text) onSend;
  final VoidCallback? onEscape;
  final bool enabled;
  final bool autofocus;

  /// The box's text, kept by a caller that outlives this (a sheet closed
  /// and opened again keeps what was half written).
  final TextEditingController? text;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  late final TextEditingController _text =
      widget.text ?? TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _text.addListener(_changed);
    _focus.onKeyEvent = (node, event) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      if (event.logicalKey == LogicalKeyboardKey.enter &&
          !HardwareKeyboard.instance.isShiftPressed) {
        _send();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape &&
          widget.onEscape != null) {
        widget.onEscape!();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  String _last = '';

  void _changed() {
    if (_text.text == _last) return;
    _last = _text.text;
    widget.controller.input(_text.text);
    setState(() {});
  }

  @override
  void dispose() {
    _text.removeListener(_changed);
    if (widget.text == null) _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final text = _text.text.trim();
    if (text.isEmpty || !widget.enabled) return;
    if (widget.onSend(text)) _text.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final ready = widget.enabled && _text.text.trim().isNotEmpty;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(
          child: TextField(
            controller: _text,
            focusNode: _focus,
            enabled: widget.enabled,
            minLines: 1,
            maxLines: 5,
            maxLength: 2000,
            buildCounter:
                (_, {required currentLength, required isFocused, maxLength}) =>
                    null,
            textCapitalization: TextCapitalization.sentences,
            keyboardType: TextInputType.multiline,
            decoration: InputDecoration(hintText: widget.hint, isDense: true),
          ),
        ),
        const SizedBox(width: Tk.s2),
        SizedBox.square(
          dimension: 40,
          child: IconButton.filled(
            tooltip: l.sessionChatSend,
            padding: EdgeInsets.zero,
            style: IconButton.styleFrom(
              backgroundColor: c.accentFill,
              foregroundColor: c.onAccent,
              disabledBackgroundColor: c.surfaceHigh,
              disabledForegroundColor: c.textFaint,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: ready ? _send : null,
            icon: const Icon(PsIcons.paperPlaneRight, size: 18),
          ),
        ),
      ],
    );
  }
}

/// A round letter for a person (their name's first).
class ChatAvatar extends StatelessWidget {
  const ChatAvatar({required this.name, this.size = 32, super.key});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final letter = name.trim().isEmpty
        ? '?'
        : String.fromCharCode(name.trim().runes.first).toUpperCase();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.accentMuted,
          shape: BoxShape.circle,
        ),
        child: Text(
          letter,
          style: TextStyle(
            color: c.accent,
            fontWeight: FontWeight.w700,
            fontSize: size * 0.44,
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// A new message while chat is closed: the sender, one line of it and
/// Open, under the toolbar for a few seconds (in place of a pop-up).
class ChatPreview extends StatelessWidget {
  const ChatPreview({
    required this.from,
    required this.text,
    required this.onOpen,
    super.key,
  });

  final String from;
  final String text;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      liveRegion: true,
      label: l.chatPreview(from),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8)),
          ],
        ),
        child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.borderStrong),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s3, 10, Tk.s2, 10),
            child: Row(
              children: <Widget>[
                ChatAvatar(name: from),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        from,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.labelLarge?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        text.replaceAll('\n', ' '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(
                          fontSize: 13,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(onPressed: onOpen, child: Text(l.sessionChatOpen)),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// Whether the app is the window in front ([AppLifecycleState.resumed]):
/// a message read out of sight isn't Seen, and gets the chime.
bool appInFront() =>
    WidgetsBinding.instance.lifecycleState == null ||
    WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
