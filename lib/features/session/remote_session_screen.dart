import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:irondash_engine_context/irondash_engine_context.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../src/rust/api/session.dart' as rust;
import '../../src/rust/api/texture.dart' as tex;
import '../../src/rust/api/rdp.dart' as rdp;
import '../../src/rust/api/vnc.dart' as vnc;
import '../hosts/model/host.dart';
import 'keysym.dart';
import 'scancode.dart';

/// A live remote desktop session, VNC or RDP.
///
/// Pixels arrive in a platform texture written by Rust, so nothing about the
/// framebuffer crosses the bridge. Only lifecycle events come back on a stream,
/// and only input goes the other way.
class RemoteSessionScreen extends StatefulWidget {
  const RemoteSessionScreen({
    required this.host,
    this.passwordOverride,
    super.key,
  });

  final Host host;

  /// Bypasses the keychain. Only used by the scripted connectivity test, where
  /// there is no keychain to read from.
  final String? passwordOverride;

  @override
  State<RemoteSessionScreen> createState() => _RemoteSessionScreenState();
}

class _RemoteSessionScreenState extends State<RemoteSessionScreen> {
  final FocusNode _focus = FocusNode();

  int? _textureId;
  StreamSubscription<rust.BridgeEvent>? _events;
  String _status = 'Connecting';
  bool _hasFrame = false;
  Size _remote = const Size(1024, 768);
  int _buttons = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  @override
  void dispose() {
    _events?.cancel();
    final id = _textureId;
    if (id != null) {
      // Closing drops the input channel, which is what ends the session
      // thread on the Rust side for both protocols.
      if (widget.host.protocol == Protocol.vnc) {
        unawaited(vnc.closeVncSession(textureId: id));
      } else {
        unawaited(rdp.closeRdpSession(textureId: id));
      }
      unawaited(tex.disposeTexture(textureId: id));
    }
    _focus.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final host = widget.host;
    final scope = AppScope.of(context);

    try {
      final handle = await EngineContext.instance.getEngineHandle();
      // The texture starts at a provisional size; the server tells us the real
      // one and the sink reallocates on SetResolution.
      final id = await tex.createFrameTexture(
        engineHandle: handle,
        width: _remote.width.toInt(),
        height: _remote.height.toInt(),
      );
      if (!mounted) return;
      setState(() => _textureId = id);

      final password =
          widget.passwordOverride ?? await scope.vault.password(host.id) ?? '';
      final isVnc = widget.host.protocol == Protocol.vnc;
      final request = rust.SessionRequest(
        protocol: isVnc ? rust.BridgeProtocol.vnc : rust.BridgeProtocol.rdp,
        host: host.address,
        port: host.port,
        // VNC authentication is password-only in the common case, but the
        // engine requires a username, so fall back to a placeholder rather
        // than failing validation for a field the protocol ignores.
        username: (host.username?.isNotEmpty ?? false)
            ? host.username!
            : (isVnc ? 'vnc' : ''),
        password: password,
        authMode: switch (host.authMode) {
          AuthMode.auto => rust.BridgeAuthMode.auto,
          AuthMode.tlsOnly => rust.BridgeAuthMode.tlsOnly,
          AuthMode.nla => rust.BridgeAuthMode.nla,
        },
        width: _remote.width.toInt(),
        height: _remote.height.toInt(),
      );

      final stream = isVnc
          ? vnc.openVncSession(request: request, textureId: id)
          : rdp.openRdpSession(request: request, textureId: id);
      _events = stream.listen(
        _onEvent,
        onError: (Object e) => _setStatus('$e'),
      );
    } catch (e) {
      _setStatus('$e');
    }
  }

  void _setStatus(String s) {
    debugPrint('SESSIONSTATUS $s');
    if (mounted) setState(() => _status = s);
  }

  void _onEvent(rust.BridgeEvent event) {
    // Printed so a scripted run can assert on the lifecycle without a UI.
    debugPrint('SESSIONEVENT ${event.runtimeType}');
    if (!mounted) return;
    switch (event) {
      case rust.BridgeEvent_Connecting():
        _setStatus('Connecting');
      case rust.BridgeEvent_Authenticating():
        _setStatus('Authenticating');
      case rust.BridgeEvent_Connected(:final width, :final height):
        setState(() {
          _status = 'Connected';
          _remote = Size(width.toDouble(), height.toDouble());
        });
        unawaited(AppScope.of(context).hosts.markConnected(widget.host.id));
      case rust.BridgeEvent_FirstFrame():
        // Only now is there anything to look at. Connected on its own is not
        // enough, which the Phase 0 spike demonstrated the hard way.
        setState(() {
          _hasFrame = true;
          _status = 'Connected';
        });
      case rust.BridgeEvent_Resized(:final width, :final height):
        setState(() => _remote = Size(width.toDouble(), height.toDouble()));
      case rust.BridgeEvent_Clipboard(:final text):
        unawaited(Clipboard.setData(ClipboardData(text: text)));
      case rust.BridgeEvent_Disconnected(:final reason):
        setState(() {
          _hasFrame = false;
          _status = reason == null ? 'Disconnected' : 'Disconnected: $reason';
        });
      case rust.BridgeEvent_Error(:final message):
        setState(() {
          _hasFrame = false;
          _status = message;
        });
    }
  }

  /// Converts a local pointer position into remote framebuffer coordinates.
  Offset _toRemote(Offset local, Size widgetSize) {
    if (widgetSize.width <= 0 || widgetSize.height <= 0) return Offset.zero;
    final scale = (_remote.width / widgetSize.width).clamp(0.0001, double.infinity);
    final scaleY = (_remote.height / widgetSize.height).clamp(0.0001, double.infinity);
    return Offset(
      (local.dx * scale).clamp(0, _remote.width - 1),
      (local.dy * scaleY).clamp(0, _remote.height - 1),
    );
  }

  bool get _isVnc => widget.host.protocol == Protocol.vnc;

  /// Sends the pointer position, in remote coordinates, to whichever protocol
  /// this session speaks.
  void _sendPointer(Offset local, Size box) {
    final id = _textureId;
    if (id == null) return;
    final p = _toRemote(local, box);
    final x = p.dx.toInt();
    final y = p.dy.toInt();
    if (_isVnc) {
      unawaited(vnc.sendPointer(textureId: id, x: x, y: y, buttons: _buttons));
    } else {
      unawaited(rdp.sendRdpPointer(textureId: id, x: x, y: y));
    }
  }

  /// Applies a new button mask. VNC takes the whole mask with every pointer
  /// event; RDP wants an explicit press or release per button, so only the
  /// buttons that actually changed are sent.
  void _setButtons(int mask, Offset local, Size box) {
    final id = _textureId;
    final previous = _buttons;
    _buttons = mask;
    if (id == null) return;
    if (_isVnc) {
      _sendPointer(local, box);
      return;
    }
    _sendPointer(local, box);
    for (var bit = 0; bit < 3; bit++) {
      final was = previous & (1 << bit) != 0;
      final now = mask & (1 << bit) != 0;
      if (was != now) {
        unawaited(rdp.sendRdpButton(textureId: id, button: bit, down: now));
      }
    }
  }

  void _onScroll(PointerScrollEvent e, Size box) {
    final id = _textureId;
    if (id == null) return;
    final dy = e.scrollDelta.dy;
    final dx = e.scrollDelta.dx;
    if (_isVnc) {
      // RFB has no wheel message: a notch is a click of button 4 (up),
      // 5 (down), 6 (left) or 7 (right).
      final bit = dy < 0 ? 3 : dy > 0 ? 4 : dx < 0 ? 5 : dx > 0 ? 6 : -1;
      if (bit < 0) return;
      final p = _toRemote(e.localPosition, box);
      for (final pressed in <bool>[true, false]) {
        unawaited(
          vnc.sendPointer(
            textureId: id,
            x: p.dx.toInt(),
            y: p.dy.toInt(),
            buttons: pressed ? _buttons | (1 << bit) : _buttons,
          ),
        );
      }
      return;
    }
    // RDP: 120 units is one notch, positive is away from the user.
    if (dy != 0) {
      unawaited(
        rdp.sendRdpWheel(textureId: id, vertical: true, units: dy < 0 ? 120 : -120),
      );
    }
    if (dx != 0) {
      unawaited(
        rdp.sendRdpWheel(textureId: id, vertical: false, units: dx < 0 ? -120 : 120),
      );
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final id = _textureId;
    if (id == null) return KeyEventResult.ignored;
    final down = event is! KeyUpEvent;

    if (_isVnc) {
      // RFB has no autorepeat of its own; the server repeats held keys.
      if (event is KeyRepeatEvent) return KeyEventResult.handled;
      final keysym = Keysym.forKey(event.logicalKey);
      if (keysym == null) return KeyEventResult.ignored;
      unawaited(vnc.sendKey(textureId: id, keysym: keysym, down: down));
      return KeyEventResult.handled;
    }

    // RDP carries physical key positions and lets the remote apply its own
    // layout. Repeats are forwarded as further key-downs, which is what a real
    // keyboard sends.
    final scancode = Scancode.forKey(event.physicalKey);
    if (scancode != null) {
      unawaited(rdp.sendRdpKey(textureId: id, scancode: scancode, down: down));
      return KeyEventResult.handled;
    }
    // No physical position (an unusual key, or synthesized text): fall back
    // to sending the character itself.
    final text = event.character;
    if (text != null && text.isNotEmpty) {
      for (final rune in text.runes) {
        unawaited(rdp.sendRdpUnicode(textureId: id, codepoint: rune, down: down));
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final id = _textureId;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: c.canvas,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(widget.host.label),
            Text(
              widget.host.endpoint,
              style: monoStyle(context, size: 11, color: c.textFaint),
            ),
          ],
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: Tk.s4),
            child: Row(
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _hasFrame ? c.reachable : c.sleeping,
                  ),
                ),
                const SizedBox(width: Tk.s2),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 280),
                  child: Text(
                    _status,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      body: id == null
          ? Center(
              child: Text(_status, style: monoStyle(context)),
            )
          : Focus(
              focusNode: _focus,
              autofocus: true,
              onKeyEvent: _onKey,
              // The listener sits inside the AspectRatio so pointer positions
              // are measured against the desktop as drawn, not the letterboxed
              // area around it. Outside it, every click lands offset whenever
              // the window and remote aspect ratios differ.
              child: Center(
                child: AspectRatio(
                  aspectRatio: _remote.width / _remote.height,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final box = Size(constraints.maxWidth, constraints.maxHeight);
                      return MouseRegion(
                        onHover: (e) => _sendPointer(e.localPosition, box),
                        child: Listener(
                          onPointerDown: (e) {
                            _focus.requestFocus();
                            _setButtons(_maskFor(e.buttons), e.localPosition, box);
                          },
                          onPointerMove: (e) => _sendPointer(e.localPosition, box),
                          onPointerUp: (e) =>
                              _setButtons(_maskFor(e.buttons), e.localPosition, box),
                          onPointerSignal: (e) {
                            if (e is PointerScrollEvent) _onScroll(e, box);
                          },
                          child: Stack(
                            fit: StackFit.expand,
                            children: <Widget>[
                              Texture(textureId: id),
                              if (!_hasFrame)
                                ColoredBox(
                                  color: Colors.black.withValues(alpha: 0.75),
                                  child: Center(
                                    child: Text(
                                      _status,
                                      style: monoStyle(context, size: 13),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
    );
  }

  /// Converts Flutter's pointer button bits to the RFB/RDP convention:
  /// bit 0 left, bit 1 middle, bit 2 right.
  static int _maskFor(int flutterButtons) => Keysym.buttonMask(
    left: flutterButtons & kPrimaryMouseButton != 0,
    middle: flutterButtons & kMiddleMouseButton != 0,
    right: flutterButtons & kSecondaryMouseButton != 0,
  );
}
