part of 'remote_session_screen.dart';

/// Draw in a remote session (next4-design.html, section 2; the browser
/// viewer's is the same): a mode of its own, so a stroke never turns into a
/// click on the computer. Offered when the computer's About says it shows
/// strokes (an agent, a phone being helped), while only watching too.
/// In Draw the pointer, a pen, a stylus and one finger draw; two fingers
/// still move and zoom the picture; nothing of the pointer, touch or wheel
/// reaches the computer, and keys do as before but Esc, which leaves.
mixin _SessionDraw on State<_RemoteSession> {
  /// The screen this is part of.
  _RemoteSessionScreenState get _s => this as _RemoteSessionScreenState;

  late final DrawSession _draw = DrawSession(send: _sendDraw);

  /// This person's color is set (once, at the first About).
  bool _drawColorSet = false;

  /// Which pointer draws, and two fingers' pinch.
  late final DrawInput _drawInput = DrawInput(_draw, at: _drawAt, pinch: _s.pinch);

  void _sendDraw(String json) {
    final id = _s._textureId;
    if (id == null) return;
    agent.agentDraw(textureId: id, json: json);
  }

  /// A touch screen's bar: a finger's size (by platform, as the session
  /// bar's).
  static bool get _drawTouchScreen => Platform.isAndroid || Platform.isIOS;

  /// The hint's words, "taps" (and no "Esc to stop") or "clicks": by the
  /// pointer last used on the picture, a touch screen's to start with, so a
  /// touch laptop says taps once touched; the browser viewer's the same.
  late bool _drawTouchWords = _drawTouchScreen;

  /// The hint's words follow the pointer pressed on the picture: a finger
  /// taps, a mouse or a trackpad clicks (a pen leaves them be).
  void _drawPointerKind(PointerDeviceKind kind) {
    final touch = switch (kind) {
      PointerDeviceKind.touch => true,
      PointerDeviceKind.mouse || PointerDeviceKind.trackpad => false,
      _ => _drawTouchWords,
    };
    if (touch != _drawTouchWords) setState(() => _drawTouchWords = touch);
  }

  /// The computer's About: whether it shows strokes, and whether they're in
  /// its picture.
  static (bool, bool) _aboutDraws(rust.BridgeEvent_AgentAbout about) => (about.draws, about.drawsInPicture);

  void _drawAbout(rust.BridgeEvent_AgentAbout about) {
    final (draws, inPicture) = _aboutDraws(about);
    setState(() => _draw.about(draws: draws, inPicture: inPicture));
    if (draws && !_drawColorSet) {
      _drawColorSet = true;
      unawaited(_drawOwnColor());
    }
  }

  /// The color picked on this device, else this person's own: by the
  /// account's name, else the device's (as the viewer and the agent work
  /// it out).
  Future<void> _drawOwnColor() async {
    final settings = AppScope.of(context).settings;
    final picked = settings.drawColor;
    if (picked != null && drawPalette.contains(picked)) {
      _draw.setColor(picked);
      return;
    }
    final account = settings.serverAccountName?.trim();
    final name = account != null && account.isNotEmpty ? account : await deviceName();
    if (mounted) _draw.setColor(colorFor(name));
  }

  /// Another viewer's drawing (the computer's "D").
  void _drawRemote(String json) => _draw.remote(json);

  /// The connection dropped: nothing drawn stays.
  void _drawReset() => _draw.reset();

  void _toggleDraw() {
    final on = !_draw.on;
    // Captured, the mouse would still speak to the computer.
    if (on && _s._mouseCaptured) unawaited(_s._captureMouse(false));
    setState(() => _draw.setOn(on));
  }

  /// D toggles Draw where keys don't reach the computer (only watching);
  /// Esc leaves it (and isn't sent). Whether the key was Draw's.
  bool _drawKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final keys = HardwareKeyboard.instance;
    final what = drawKeyFor(
      event.logicalKey,
      on: _draw.on,
      offered: _draw.offered && _s._hasFrame,
      keysToComputer: !_s._viewOnly,
      modifiers: keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed || keys.isShiftPressed,
      picking: _draw.picking,
    );
    if (what == DrawKey.none) return false;
    _s._swallowUp.add(event.physicalKey);
    switch (what) {
      // The picker first, then Draw, as the viewer's Esc.
      case DrawKey.closePicker:
        _draw.setPicking(false);
      case DrawKey.leave:
        setState(() => _draw.setOn(false));
      case DrawKey.toggle:
        _toggleDraw();
      case DrawKey.none:
    }
    return true;
  }

  /// [local] as fractions of the shown picture, as pointer input maps it.
  Offset _drawAt(Offset local) {
    final remote = _s._viewport.toRemote(local);
    final size = _s._viewport.remote;
    if (size.isEmpty) return Offset.zero;
    return Offset(remote.dx / size.width, remote.dy / size.height);
  }

  /// The desktop's pointer events in Draw: whether this one was Draw's (and
  /// so goes nowhere else).
  bool _drawPointerEvent(PointerEvent e) {
    if (!_drawInput.handle(e)) return false;
    if (e is PointerDownEvent) _drawPointerKind(e.kind);
    // Nothing to the computer; the top edge still brings the toolbar.
    if (e is PointerHoverEvent && e.localPosition.dy < 36) _s._pokeChrome();
    return true;
  }

  /// The wheel does nothing in Draw; a trackpad's pinch still zooms.
  bool _drawSignal() => _draw.on;

  bool _drawPanZoom(PointerPanZoomUpdateEvent e) {
    if (!_draw.on) return false;
    if ((e.scale / _s._lastPanZoomScale - 1).abs() > 0.001) _s._onPanZoomUpdate(e);
    return true;
  }

  /// The pointer over the picture in Draw: a crosshair.
  MouseCursor? get _drawCursor => _draw.on ? SystemMouseCursors.precise : null;

  /// Draw's button in the session bar: shown when the computer shows
  /// strokes, only watching too.
  Widget? _drawButton(AppLocalizations l) {
    if (!_draw.offered) return null;
    final c = PsColors.of(context);
    return IconButton(
      key: const ValueKey<String>('session-draw'),
      tooltip: _draw.on ? l.sessionDrawStop : l.sessionDraw,
      isSelected: _draw.on,
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accentMuted : null),
      ),
      icon: Icon(_draw.on ? PsIcons.scribbleFill : PsIcons.scribble),
      onPressed: _s._hasFrame ? _toggleDraw : null,
    );
  }

  /// What's drawn, over the shown picture (its zoom and pan move it too).
  Widget? _drawLayer(Rect rect) => _draw.offered ? Positioned.fromRect(rect: rect, child: DrawLayer(draw: _draw)) : null;

  /// The hint under the toolbar and the draw bar at the bottom of the
  /// picture, while in Draw.
  List<Widget> _drawOverlays(BuildContext context, {required double top, required bool chrome, required bool live}) {
    final motion = MediaQuery.disableAnimationsOf(context) ? Duration.zero : Tk.quick;
    final shown = live && _draw.on;
    Widget appear(Widget? child, {required bool fromBelow}) => AnimatedSwitcher(
      duration: motion,
      switchInCurve: Tk.ease,
      switchOutCurve: Tk.exitReverse,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween<Offset>(begin: Offset(0, fromBelow ? 0.25 : -0.25), end: Offset.zero).animate(a),
          child: child,
        ),
      ),
      child: child ?? const SizedBox.shrink(),
    );
    // 44 px above the picture's lower edge (where it's letterboxed, the
    // picture's own), or just above Special Keys while they show, as the
    // viewer places it.
    final area = _s._viewport.area;
    final pictureBottom = math.min(area.height, _s._viewport.contentRect.bottom);
    final bottomInset = _s._keysVisible
        ? 10.0
        : math.max(0.0, area.height - pictureBottom) + 44 + (_drawTouchScreen && pictureBottom >= area.height ? MediaQuery.paddingOf(context).bottom : 0);
    return <Widget>[
      Positioned(
        top: chrome ? top + 52 : top,
        left: Tk.s3,
        right: Tk.s3,
        child: Center(
          // Out of the way of a notice there (faded while it shows), as the
          // viewer's.
          child: ValueListenableBuilder<SnackBar?>(
            valueListenable: _s._notices.current,
            builder: (context, notice, hint) => AnimatedOpacity(
              key: const ValueKey<String>('draw-hint-under'),
              opacity: notice == null ? 1 : 0,
              duration: motion,
              curve: notice == null ? Tk.ease : Tk.exit,
              child: hint,
            ),
            child: appear(shown ? DrawHint(key: const ValueKey<String>('draw-hint'), touch: _drawTouchWords) : null, fromBelow: false),
          ),
        ),
      ),
      Positioned(
        left: Tk.s2,
        right: Tk.s2,
        bottom: bottomInset,
        child: Center(
          child: LayoutBuilder(
            builder: (context, box) => appear(
              shown
                  ? ListenableBuilder(
                      key: const ValueKey<String>('draw-bar'),
                      listenable: _draw,
                      builder: (context, _) => DrawBar(
                        draw: _draw,
                        touch: _drawTouchScreen,
                        maxWidth: box.maxWidth,
                        onColor: (c) => unawaited(AppScope.of(context).settings.setDrawColor(c)),
                        // Said, not only in Keep's tip: a touch screen has
                        // no hover (the viewer says it too).
                        onKeepOn: () => _s._notices
                          ..hideCurrentSnackBar()
                          ..showSnackBar(SnackBar(content: Text(context.l10n.drawKeepHint))),
                      ),
                    )
                  : null,
              fromBelow: true,
            ),
          ),
        ),
      ),
    ];
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }
}
