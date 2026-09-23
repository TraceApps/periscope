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
      if (widget.host.protocol == Protocol.vnc) {
        unawaited(vnc.closeVncSession(textureId: id));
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

  void _sendPointer(Offset local, Size widgetSize) {
    final id = _textureId;
    // RDP input needs its own channel; sending VNC input to an RDP session
    // would be silently wrong, so it is simply not sent yet.
    if (id == null || widget.host.protocol != Protocol.vnc) return;
    final p = _toRemote(local, widgetSize);
    unawaited(
      vnc.sendPointer(
        textureId: id,
        x: p.dx.toInt(),
        y: p.dy.toInt(),
        buttons: _buttons,
      ),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final id = _textureId;
    if (id == null || widget.host.protocol != Protocol.vnc) {
      return KeyEventResult.ignored;
    }
    if (event is KeyRepeatEvent) return KeyEventResult.handled;

    final keysym = Keysym.forKey(event.logicalKey);
    if (keysym == null) return KeyEventResult.ignored;

    unawaited(
      vnc.sendKey(
        textureId: id,
        keysym: keysym,
        down: event is KeyDownEvent,
      ),
    );
    return KeyEventResult.handled;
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
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = Size(constraints.maxWidth, constraints.maxHeight);
                  return MouseRegion(
                    onHover: (e) => _sendPointer(e.localPosition, size),
                    child: Listener(
                      onPointerDown: (e) {
                        _focus.requestFocus();
                        _buttons = Keysym.buttonMask(
                          left: e.buttons & kPrimaryMouseButton != 0,
                          middle: e.buttons & kMiddleMouseButton != 0,
                          right: e.buttons & kSecondaryMouseButton != 0,
                        );
                        _sendPointer(e.localPosition, size);
                      },
                      onPointerMove: (e) => _sendPointer(e.localPosition, size),
                      onPointerUp: (e) {
                        _buttons = 0;
                        _sendPointer(e.localPosition, size);
                      },
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: _remote.width / _remote.height,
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
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
