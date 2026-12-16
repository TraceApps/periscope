part of 'remote_session_screen.dart';

/// Together in a session (next4-design.html, section 4; the browser
/// viewer's is the same): who's on the computer (the agent's "W"), the
/// faces and Watching in the bar, the people sheet, the ask card, the
/// others' named pointers ("U") and what's said as things happen ("G").
/// The agent decides who may do what; this only shows it and asks.
mixin _SessionTogether on State<_RemoteSession> {
  _RemoteSessionScreenState get _t => this as _RemoteSessionScreenState;

  /// Everyone on the computer, as last told; null from an agent from
  /// before Together, or before it's said.
  TogetherPeople? _together;

  /// How many people may be on it (About.viewers; 0: one at a time).
  int _viewers = 0;

  /// The computer's own picture has the named pointers (Linux's layer).
  bool _pointersInPicture = false;

  /// View Only was put on by watching, and comes off with control.
  bool _watchingHeld = false;

  /// The others' pointers, and when each last moved.
  final ValueNotifier<Map<int, TogetherPointer>> _togetherPointers =
      ValueNotifier<Map<int, TogetherPointer>>(const <int, TogetherPointer>{});

  /// Notices said lately, to say several close together as one.
  final List<TogetherPending> _togetherPending = <TogetherPending>[];

  /// The people sheet is open (a sheet on a phone, a panel under the faces
  /// elsewhere), and where the faces are.
  bool _peopleOpen = false;
  Rect? _peopleAnchor;
  final GlobalKey _facesKey = GlobalKey(debugLabel: 'together faces');

  final TogetherPointSender _pointSender = TogetherPointSender();
  Timer? _pointLater;

  /// Someone else is in control (or nobody): this viewer watches.
  bool get _watching => togetherBar(_together).state == 'watching';

  /// This viewer chooses the monitor shown: in control, or nobody is (the
  /// agent takes "o" from anyone then); following goes by it.
  bool get _choosesView {
    final p = _together;
    return p == null || p.control == null || p.control == p.you;
  }

  static int _nowMs() => DateTime.now().millisecondsSinceEpoch;

  void _togetherAbout(rust.BridgeEvent_AgentAbout about) {
    _viewers = about.viewers;
    _pointersInPicture = about.draws && about.drawsInPicture;
  }

  /// "W": who's on now.
  void _togetherPeople(String json) {
    TogetherPeople? p;
    try {
      final v = jsonDecode(json);
      if (v is Map) p = TogetherPeople.fromJson(v.cast<String, Object?>());
    } on FormatException {
      return;
    }
    if (p == null) return;
    final people = p;
    final ids = <int>{for (final x in people.people) x.id};
    final pointers = _togetherPointers.value;
    if (pointers.keys.any((id) => !ids.contains(id))) {
      _togetherPointers.value = <int, TogetherPointer>{
        for (final e in pointers.entries)
          if (ids.contains(e.key)) e.key: e.value,
      };
    }
    final wasWatching = _watching;
    setState(() {
      _together = people;
      if (people.people.length < 2) _peopleOpen = false;
      // Someone else in control chooses the monitor shown (picked or
      // followed): the Monitors menu says which.
      if (_t._isAgent &&
          people.control != null &&
          people.control != people.you) {
        _t._monitorShown = people.shown;
      }
    });
    final watching = _watching;
    // Watching: nothing of this device's input goes there (the agent drops
    // it anyway), as View Only, without its own notice (Together's says
    // why); in control again, as before.
    if (watching && !_t._viewOnly) {
      _watchingHeld = true;
      _t._setViewOnly(true, quiet: true);
    } else if (!watching && _watchingHeld) {
      _watchingHeld = false;
      if (_t._viewOnly && !_t._controlLimited) {
        _t._setViewOnly(false, quiet: true);
      }
    }
    if (wasWatching && !watching) _togetherPointGone();
  }

  /// "U": where someone else points, or that their pointer went.
  void _togetherPointer(int id, double x, double y, bool shown) {
    final next = Map<int, TogetherPointer>.of(_togetherPointers.value);
    if (shown) {
      next[id] = TogetherPointer(x.clamp(0, 1), y.clamp(0, 1), _nowMs());
    } else if (next.remove(id) == null) {
      return;
    }
    _togetherPointers.value = next;
  }

  /// "G": something happened among them, said quietly (the ask is the
  /// ask card's, never a notice).
  void _togetherGoings(String json) {
    TogetherGoings? g;
    try {
      final v = jsonDecode(json);
      if (v is Map) g = TogetherGoings.fromJson(v.cast<String, Object?>());
    } on FormatException {
      return;
    }
    final people = _together;
    if (g == null || people == null) return;
    final n = togetherNotice(g, people.you, people.control);
    if (n == null) return;
    final now = _nowMs();
    _togetherPending.add(TogetherPending(n.key, n.args, now));
    final say = togetherNoticeNow(context.l10n, _togetherPending, now);
    if (say == null || say.isEmpty) return;
    _t._notices
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(say)));
  }

  /// The connection dropped: who's on is said again once back.
  void _togetherReset() {
    _togetherPointers.value = const <int, TogetherPointer>{};
    _pointLater?.cancel();
    _pointLater = null;
    _pointSender.gone();
    if (_together == null && !_peopleOpen) return;
    setState(() {
      _together = null;
      _peopleOpen = false;
    });
  }

  void _togetherSend(String action, [int? person]) {
    final id = _t._textureId;
    if (id == null) return;
    try {
      agent.agentTogether(textureId: id, action: action, person: person);
    } catch (_) {
      // The session's over.
    }
  }

  /// A row's button in the people sheet.
  Future<void> _togetherAction(String action, TogetherPerson person) async {
    final l = context.l10n;
    switch (action) {
      case 'remove':
        final name = togetherName(l, person.name);
        final go = await confirmAction(
          context,
          title: l.togetherRemoveTitle(name),
          body: l.togetherRemoveBody(name, _t._host.label),
          action: l.togetherRemove,
        );
        if (!go || !mounted) return;
        _togetherSend('remove', person.id);
        setState(() => _peopleOpen = false);
      case 'hand':
        // They get control and keep helping; this helper leaves.
        final go = await confirmHandOver(
          context,
          name: togetherName(l, person.name),
          host: _t._host.label,
        );
        if (!go || !mounted) return;
        _togetherSend('hand', person.id);
        setState(() => _peopleOpen = false);
      case 'give':
        _togetherSend('give', person.id);
        setState(() => _peopleOpen = false);
      case 'take' || 'release':
        _togetherSend(action);
        setState(() => _peopleOpen = false);
      case 'ask':
        // Stays open, and the row says Asked at once (as the browser
        // viewer's); the agent's next "W" says it too.
        _togetherSend('ask');
        final p = _together;
        if (p != null && !p.asks.contains(p.you)) {
          setState(
            () => _together = TogetherPeople(
              you: p.you,
              control: p.control,
              manage: p.manage,
              people: p.people,
              asks: <int>[...p.asks, p.you],
              shown: p.shown,
              help: p.help,
            ),
          );
        }
    }
  }

  /// Invite: whether it's offered here.
  TogetherInvite get _inviteState {
    final host = _t._host;
    final server = AppScope.of(context).server;
    final d = host.fromServer ? server?.deviceFor(host) : null;
    return togetherInvite(
      fromServer: host.fromServer,
      signedIn: server?.signedIn ?? false,
      manage: d?.manage ?? false,
      temporary: d?.temporary ?? false,
      help: _together?.help ?? false,
      helper: _together?.manage ?? false,
    );
  }

  /// A one-use link for an hour, copied: whoever opens it joins watching.
  /// In a help session, Invite a Helper: a one-time link for a colleague,
  /// whom the person being helped allows first.
  Future<void> _togetherInvite() async {
    final server = AppScope.of(context).server;
    final d = server?.deviceFor(_t._host);
    if (server == null || d == null) return;
    final l = context.l10n;
    final help = _together?.help ?? false;
    String say;
    try {
      final r = help
          ? await server.api('POST', '/devices/${d.id}/helper-invites')
          : await server.api(
              'POST',
              '/devices/${d.id}/share-links',
              body: <String, Object?>{'minutes': 60, 'uses': 1, 'ask': false},
            );
      final url = r is Map ? r['url'] as String? : null;
      if (url == null || url.isEmpty) throw const FormatException();
      await Clipboard.setData(ClipboardData(text: url));
      say = help ? l.togetherInviteHelperCopied : l.togetherInviteCopied;
    } on ServerException catch (e) {
      say = e.message;
    } catch (_) {
      say = l.togetherInviteFailed;
    }
    if (!mounted) return;
    // Done with the people sheet, as the browser viewer: the notice says
    // what happened.
    if (_peopleOpen) _closePeople();
    _t._notices
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(say)));
  }

  void _openPeople() {
    final box = _facesKey.currentContext?.findRenderObject() as RenderBox?;
    final stack =
        _t._desktopStackKey.currentContext?.findRenderObject() as RenderBox?;
    Rect? anchor;
    if (box != null && stack != null && box.attached && stack.attached) {
      final at = box.localToGlobal(Offset.zero, ancestor: stack);
      anchor = at & box.size;
    }
    _t._toolbarHovered = true;
    _t._barFold.hold();
    setState(() {
      _peopleAnchor = anchor;
      _peopleOpen = true;
    });
  }

  void _closePeople() {
    _t._toolbarHovered = false;
    setState(() => _peopleOpen = false);
    _t._pokeChrome();
  }

  /// While watching, this device's pointer over the picture goes to the
  /// others (30 a second at most) as its named pointer.
  void _togetherPoint(Offset local) {
    final id = _t._textureId;
    if (id == null || _viewers <= 0 || !_watching) return;
    if (!_t._viewport.contentRect.contains(local)) {
      _togetherPointGone();
      return;
    }
    _pointLater?.cancel();
    final wait = _pointSender.move(_nowMs());
    if (wait > 0) {
      // Too soon: the newest place goes once it may, so where the pointer
      // stops always reaches the others.
      _pointLater = Timer(
        Duration(milliseconds: wait),
        () => _togetherPointSend(local),
      );
      return;
    }
    _togetherPointSend(local);
  }

  void _togetherPointSend(Offset local) {
    _pointLater = null;
    final id = _t._textureId;
    if (id == null || !mounted || !_watching) return;
    final at = _t._drawAt(local);
    _pointSender.sent(_nowMs());
    try {
      agent.agentPoint(textureId: id, x: at.dx, y: at.dy);
    } catch (_) {
      // The session's over.
    }
  }

  void _togetherPointGone() {
    _pointLater?.cancel();
    _pointLater = null;
    final id = _t._textureId;
    if (id == null || !_pointSender.gone()) return;
    try {
      agent.agentPointGone(textureId: id);
    } catch (_) {
      // The session's over.
    }
  }

  /// Beside the computer's name: Watching (while watching) and the faces.
  List<Widget> _togetherBadges() {
    final p = _together;
    final why = togetherWatchingText(context.l10n, p);
    return <Widget>[
      if (why != null) WatchingChip(why: why, onTap: _openPeople),
      if (togetherFaces(p).faces.isNotEmpty)
        TogetherFaces(key: _facesKey, people: p, onTap: _openPeople),
    ];
  }

  /// Someone asked this viewer (in control) for control.
  Widget? _togetherAskCard({required bool narrow}) {
    final p = _together;
    final ask = togetherAsking(p);
    if (p == null || ask == null) return null;
    return TogetherAskCard(
      key: ValueKey<String>('together-ask-${ask.id}'),
      name: togetherName(context.l10n, ask.name),
      color: togetherColor(p.byId(ask.id)?.color ?? ''),
      wide: !narrow,
      onNotNow: () => _togetherSend('no', ask.id),
      onGive: () => _togetherSend('give', ask.id),
    );
  }

  /// The others' named pointers, over the shown picture.
  Widget? _togetherPointersLayer(Rect rect) {
    final p = _together;
    if (p == null || p.people.length < 2 || _pointersInPicture) return null;
    final l = context.l10n;
    return Positioned.fromRect(
      rect: rect,
      child: ValueListenableBuilder<Map<int, TogetherPointer>>(
        valueListenable: _togetherPointers,
        builder: (context, at, _) => TogetherPointersView(
          pointers: togetherPointersShown(
            _together,
            at,
            inPicture: _pointersInPicture,
            nameOf: (n) => togetherName(l, n),
          ),
        ),
      ),
    );
  }

  /// The people sheet or panel, while open.
  Widget? _peopleOverlay({required bool narrow, required double bottomInset}) {
    if (!_peopleOpen || _together == null) return null;
    final panel = TogetherPeoplePanel(
      host: _t._host.label,
      people: _together,
      invite: _inviteState,
      onInvite: () => unawaited(_togetherInvite()),
      onAction: (a, p) => unawaited(_togetherAction(a, p)),
    );
    final anchor = _peopleAnchor;
    final Widget view = narrow || anchor == null
        ? TogetherSheet(
            onClose: _closePeople,
            bottomInset: bottomInset,
            child: panel,
          )
        : TogetherPopover(anchor: anchor, onClose: _closePeople, child: panel);
    return Positioned.fill(
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _closePeople();
        },
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.escape): _closePeople,
          },
          child: FocusScope(autofocus: true, child: view),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _pointLater?.cancel();
    _togetherPointers.dispose();
    super.dispose();
  }
}
