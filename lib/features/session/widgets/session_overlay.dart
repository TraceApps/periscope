import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/adaptive.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/periscope_mark.dart';
import '../../hosts/model/host_os.dart';
import '../../hosts/ui/os_badge.dart';
import '../../../l10n/l10n.dart';

/// Where a session is, for everything before the first picture and after
/// the last.
enum SessionStage {
  tunnel,
  connecting,
  verifying,
  signingIn,
  firstPicture,
  reconnecting,
  live,
  ended,
}

/// The screen shown over the desktop while there is nothing to look at: an
/// animated sonar and the steps so far while connecting, or what went wrong
/// and what to do about it once it has ended.
class SessionStateOverlay extends StatefulWidget {
  const SessionStateOverlay({
    required this.stage,
    required this.hostLabel,
    required this.endpoint,
    required this.detail,
    required this.onReconnect,
    required this.onClose,
    this.onStopRetrying,
    this.onEdit,
    this.technical,
    this.onWakeAndConnect,
    this.neverConnected = false,
    this.retrying = false,
    this.againLabel,
    this.backdrop,
    this.os,
    super.key,
  });

  /// The desktop as last seen, drawn softly behind while connecting: the
  /// picture on the host's card, carried into its session.
  final Uint8List? backdrop;

  /// What the machine runs; its logo stands in for Periscope's.
  final HostOs? os;

  final SessionStage stage;
  final String hostLabel;
  final String endpoint;

  /// The most specific thing known: a server message, an error.
  final String detail;
  final VoidCallback onReconnect;
  final VoidCallback onClose;

  /// Cancel while it reconnects: given up on, the session left ended with
  /// Reconnect (as the browser's), rather than closed. [onClose] without one.
  final VoidCallback? onStopRetrying;
  final VoidCallback? onEdit;

  /// The error as the protocol reported it, when [detail] puts it in plain
  /// words: behind Details, to copy into a bug report or a search.
  final String? technical;

  /// Wakes the machine and connects once it answers; set when it can be
  /// woken and the session failed to reach it.
  final VoidCallback? onWakeAndConnect;

  /// It failed before ever showing the desktop: "couldn't connect", not
  /// "disconnected".
  final bool neverConnected;

  /// Trying again on its own after a working session dropped: a short
  /// interruption, so the desktop stays in sight, dimmed, under a small
  /// note rather than the whole connecting page.
  final bool retrying;

  /// The ended page's way on, when it isn't Try Again or Reconnect:
  /// Connect Here, after another took the session over.
  final String? againLabel;

  @override
  State<SessionStateOverlay> createState() => _SessionStateOverlayState();
}

class _SessionStateOverlayState extends State<SessionStateOverlay>
    with SingleTickerProviderStateMixin {
  bool _showTechnical = false;

  /// Still connecting after a while: say why it might be slow.
  bool _slow = false;
  Timer? _slowTimer;
  SessionStage? _timedStage;

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  bool _motion = true;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = !MediaQuery.disableAnimationsOf(context);
    if (motion != _motion) {
      _motion = motion;
      if (!_motion) _pulse.value = 0;
    }
    _sync();
  }

  @override
  void didUpdateWidget(SessionStateOverlay old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    // Each step of connecting gets its own while before the hint shows.
    if (_timedStage != widget.stage) {
      _timedStage = widget.stage;
      _slowTimer?.cancel();
      _slow = false;
      if (widget.stage != SessionStage.live &&
          widget.stage != SessionStage.ended) {
        _slowTimer = Timer(const Duration(seconds: 8), () {
          if (mounted) setState(() => _slow = true);
        });
      }
    }
    final animate = widget.stage != SessionStage.ended && _motion;
    if (animate && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!animate && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  String _stageLabel(AppLocalizations l) => switch (widget.stage) {
    SessionStage.tunnel => l.sessionStageTunnel,
    SessionStage.connecting => l.sessionStageConnecting,
    SessionStage.verifying => l.sessionStageVerifying,
    SessionStage.signingIn => l.sessionStageSigningIn,
    SessionStage.firstPicture => l.sessionStageFirstPicture,
    SessionStage.reconnecting => l.sessionStageReconnecting,
    SessionStage.live => '',
    SessionStage.ended => l.sessionStageEnded,
  };

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final ended = widget.stage == SessionStage.ended;

    final backdrop = widget.backdrop;
    if (widget.retrying && !ended) return _retryingView(context, c, t, l);
    // Clipped: a blur paints past its child's edges (about three times its
    // sigma), which put the last picture's colors over the tab bar and the
    // sidebar. The web console's container clips the same way.
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: c.canvas),
          if (backdrop != null)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 36,
                sigmaY: 36,
                tileMode: TileMode.clamp,
              ),
              child: Opacity(
                opacity: ended ? 0.25 : 0.55,
                child: Image.memory(
                  backdrop,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.2),
                radius: 1.1,
                colors: <Color>[
                  Color.lerp(
                    c.canvas,
                    ended ? c.danger : c.accent,
                    0.08,
                  )!.withValues(alpha: backdrop == null ? 1 : 0.55),
                  c.canvas.withValues(alpha: backdrop == null ? 1 : 0.85),
                ],
              ),
            ),
            child: _OffTheCrease(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(Tk.s5),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: AnimatedSwitcher(
                    duration: Tk.move,
                    child: ended
                        ? _ended(context, c, t, l)
                        : _connecting(context, c, t, l),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _retryingView(
    BuildContext context,
    PsColors c,
    TextTheme t,
    AppLocalizations l,
  ) {
    final backdrop = widget.backdrop;
    final counting = widget.stage == SessionStage.reconnecting;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: c.surround),
          // The picture as it was, held still, grayed and softened, so it
          // reads as not live (the web console and the browser viewer do the
          // same).
          if (backdrop != null)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
              child: ColorFiltered(
                colorFilter: const ColorFilter.matrix(<double>[
                  0.2126, 0.7152, 0.0722, 0, 0, //
                  0.2126, 0.7152, 0.0722, 0, 0, //
                  0.2126, 0.7152, 0.0722, 0, 0, //
                  0, 0, 0, 1, 0,
                ]),
                child: Opacity(
                  opacity: 0.4,
                  child: Image.memory(
                    backdrop,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                  ),
                ),
              ),
            ),
          _OffTheCrease(
            child: Padding(
              padding: const EdgeInsets.all(Tk.s4),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.surfaceRaised.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(Tk.radiusLg),
                    border: Border.all(color: c.borderStrong),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Tk.s4,
                      Tk.s4,
                      Tk.s2,
                      Tk.s2,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: Tk.s3),
                            Expanded(
                              child: Text(
                                widget.detail,
                                style: t.bodyMedium?.copyWith(
                                  color: c.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: Tk.s2),
                          ],
                        ),
                        const SizedBox(height: Tk.s2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: <Widget>[
                            TextButton(
                              onPressed: widget.onStopRetrying ?? widget.onClose,
                              child: Text(l.commonCancel),
                            ),
                            if (counting)
                              TextButton(
                                onPressed: widget.onReconnect,
                                child: Text(l.sessionReconnectNow),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _connecting(
    BuildContext context,
    PsColors c,
    TextTheme t,
    AppLocalizations l,
  ) {
    final backdrop = widget.backdrop;
    return Column(
      key: const ValueKey<String>('connecting'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // The computer as it was last seen, sharper than the backdrop, with
        // what it runs as a badge on its corner; Periscope's mark, sonar
        // going out from it, when there's no picture yet. The web console
        // and the browser viewer show the same.
        // Without a picture, always the periscope over drifting water (not
        // the computer's badge): the brand's one connecting moment, the same
        // as the viewer's and the web console's.
        if (backdrop != null)
          _Lens(picture: backdrop, os: widget.os, pulse: _pulse)
        else
          const PeriscopeMark(size: 84, animate: true),
        const SizedBox(height: Tk.s5),
        Text(
          widget.hostLabel,
          style: t.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Tk.s1),
        Text(
          widget.endpoint,
          style: monoStyle(context, size: 12.5, color: c.textFaint),
        ),
        const SizedBox(height: Tk.s4),
        // Where it's got to, in one line, rather than a row of steps.
        Semantics(
          liveRegion: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: c.accentFill,
                ),
              ),
              const SizedBox(width: Tk.s2),
              Flexible(
                child: Text(
                  _stageLabel(l),
                  style: t.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
        if (_slow && widget.stage != SessionStage.verifying)
          Padding(
            padding: const EdgeInsets.only(top: Tk.s3),
            child: Text(
              l.sessionSlowHint(widget.hostLabel),
              style: t.bodySmall?.copyWith(color: c.textSecondary),
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: Tk.s5),
        TextButton(onPressed: widget.onClose, child: Text(l.commonCancel)),
      ],
    );
  }

  Widget _ended(
    BuildContext context,
    PsColors c,
    TextTheme t,
    AppLocalizations l,
  ) {
    return Column(
      key: const ValueKey<String>('ended'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: c.dangerMuted,
            shape: BoxShape.circle,
          ),
          child: Icon(PsIcons.linkBreak, size: 30, color: c.danger),
        ),
        const SizedBox(height: Tk.s4),
        Text(
          widget.neverConnected
              ? l.sessionCouldNotConnectTitle(widget.hostLabel)
              : l.sessionEndedTitle(widget.hostLabel),
          style: t.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Tk.s2),
        // What happened, in words; the protocol's own message on request.
        SelectableText(
          widget.detail,
          textAlign: TextAlign.center,
          style: t.bodyMedium?.copyWith(color: c.textSecondary),
        ),
        if (widget.technical case final technical?) ...<Widget>[
          TextButton(
            onPressed: () => setState(() => _showTechnical = !_showTechnical),
            child: Text(
              _showTechnical ? l.sessionHideDetails : l.sessionDetails,
            ),
          ),
          if (_showTechnical)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Tk.s3),
              decoration: BoxDecoration(
                color: c.mono,
                borderRadius: BorderRadius.circular(Tk.radius),
                border: Border.all(color: c.border),
              ),
              child: SelectableText(
                technical,
                textAlign: TextAlign.center,
                style: monoStyle(context, size: 12, color: c.textSecondary),
              ),
            ),
        ],
        const SizedBox(height: Tk.s5),
        // Leaving on the left, what to do next on the right, the likeliest
        // last (Wake and Connect when it's asleep); on a phone, stacked
        // with that on top. The web console and the browser viewer have
        // the same order.
        LayoutBuilder(
          builder: (context, box) {
            final again =
                widget.againLabel ??
                (widget.neverConnected ? l.commonTryAgain : l.sessionReconnect);
            final wake = widget.onWakeAndConnect;
            // The web console's words for the way out.
            final close = TextButton(
              onPressed: widget.onClose,
              child: Text(l.sessionBackToComputers),
            );
            final retry = wake != null
                ? OutlinedButton.icon(
                    onPressed: widget.onReconnect,
                    icon: const Icon(PsIcons.arrowCounterClockwise, size: 18),
                    label: Text(again),
                  )
                : FilledButton.icon(
                    onPressed: widget.onReconnect,
                    icon: const Icon(PsIcons.arrowCounterClockwise, size: 18),
                    label: Text(again),
                  );
            final primary = wake == null
                ? null
                : FilledButton.icon(
                    onPressed: wake,
                    icon: const Icon(PsIcons.lightning, size: 18),
                    label: Text(l.hostsWakeAndConnect),
                  );
            if (box.maxWidth < 400) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  ?primary,
                  if (primary != null) const SizedBox(height: Tk.s2),
                  retry,
                  const SizedBox(height: Tk.s1),
                  close,
                ],
              );
            }
            return Wrap(
              spacing: Tk.s2,
              runSpacing: Tk.s2,
              alignment: WrapAlignment.center,
              children: <Widget>[close, retry, ?primary],
            );
          },
        ),
        if (widget.onEdit != null) ...<Widget>[
          const SizedBox(height: Tk.s2),
          TextButton.icon(
            onPressed: widget.onEdit,
            icon: const Icon(PsIcons.pencilSimple, size: 18),
            label: Text(l.sessionEditHost),
          ),
        ],
      ],
    );
  }
}

/// Centers [child], in the right-hand pane on a book-style foldable so no
/// words sit on the crease. The overlay reaches the window's right edge.
class _OffTheCrease extends StatelessWidget {
  const _OffTheCrease({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final hinge = verticalHingeX(context);
        final left = MediaQuery.sizeOf(context).width - box.maxWidth;
        final split = hinge == null ? null : hinge - left;
        if (split == null || split < 0 || box.maxWidth - split < 320) {
          return Center(child: child);
        }
        return Padding(
          padding: EdgeInsets.only(left: split),
          child: Center(child: child),
        );
      },
    );
  }
}

/// When the session toolbar folds away, as the browser viewer's and the web
/// console's: [delay] after the pointer leaves it ([later]) or the
/// keyboard's focus leaves [bar] (a click on the desktop, say), never while
/// the keyboard is on it. [canFold] says whether anything else holds it up
/// (the pointer over it, a menu open, no picture yet); [fold] puts it away.
class BarFold {
  BarFold({
    required this.bar,
    required this.canFold,
    required this.fold,
    this.delay = const Duration(seconds: 3),
  }) {
    bar.addListener(_focusMoved);
  }

  final FocusScopeNode bar;
  final bool Function() canFold;
  final VoidCallback fold;
  final Duration delay;
  Timer? _timer;
  bool _hadFocus = false;

  /// Folds after [delay], unless something holds it up then.
  void later() {
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      if (!bar.hasFocus && canFold()) fold();
    });
  }

  /// Stays until [later] is asked again (the keyboard came to it, the
  /// pointer is over it).
  void hold() {
    _timer?.cancel();
    _timer = null;
  }

  void _focusMoved() {
    final has = bar.hasFocus;
    if (_hadFocus && !has) later();
    _hadFocus = has;
  }

  void dispose() {
    hold();
    bar.removeListener(_focusMoved);
  }
}

/// A frosted pill floating over the desktop, holding the session's controls.
/// Its buttons are a focus scope of their own ([focus]): Tab and the arrows
/// stay on them, Home and End go to the first and last (as the browser
/// viewer's and the web console's bars), and Escape calls [onEscape] (the
/// session puts the bar away and gives the keyboard back to the computer).
class SessionToolbar extends StatelessWidget {
  const SessionToolbar({
    required this.hostLabel,
    required this.live,
    required this.actions,
    this.focus,
    this.onEscape,
    super.key,
  });

  final String hostLabel;
  final bool live;
  final List<Widget> actions;
  final FocusScopeNode? focus;
  final VoidCallback? onEscape;

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      node: focus,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (onEscape != null && event.logicalKey == LogicalKeyboardKey.escape) {
          onEscape!();
          return KeyEventResult.handled;
        }
        final ends = event.logicalKey == LogicalKeyboardKey.home
            ? node.traversalDescendants.firstOrNull
            : event.logicalKey == LogicalKeyboardKey.end
            ? node.traversalDescendants.lastOrNull
            : null;
        if (ends == null) return KeyEventResult.ignored;
        ends.requestFocus();
        return KeyEventResult.handled;
      },
      child: _pill(context),
    );
  }

  Widget _pill(BuildContext context) {
    final c = PsColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(Tk.radiusLg),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          height: 48,
          padding: const EdgeInsets.only(left: Tk.s4, right: Tk.s1),
          decoration: BoxDecoration(
            color: c.surfaceRaised.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(Tk.radiusLg),
            border: Border.all(color: c.borderStrong.withValues(alpha: 0.7)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: live ? c.reachable : c.sleeping,
                ),
              ),
              const SizedBox(width: Tk.s2),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width < 520 ? 120 : 180,
                ),
                child: Text(
                  hostLabel,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              const SizedBox(width: Tk.s2),
              Container(width: 1, height: 22, color: c.border),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }
}

/// The last picture as the hero while connecting: rounded, sharp, a thin
/// ring of light going round it while it waits, and what the computer runs
/// as a badge on its corner.
class _Lens extends StatelessWidget {
  const _Lens({required this.picture, required this.pulse, this.os});

  final Uint8List picture;
  final HostOs? os;
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final width = (MediaQuery.sizeOf(context).width - 2 * Tk.s5).clamp(
      160.0,
      280.0,
    );
    return SizedBox(
      width: width,
      height: width * 10 / 16,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned.fill(
            child: AnimatedBuilder(
              animation: pulse,
              builder: (context, child) => CustomPaint(
                foregroundPainter: _Sweep(pulse.value, c.accent),
                child: child,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Tk.radiusLg),
                child: Image.memory(
                  picture,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
          if (os case final os?)
            Positioned(
              right: -10,
              bottom: -10,
              child: OsBadge(os: os, size: 36),
            ),
        ],
      ),
    );
  }
}

/// A short arc of light running round a rounded rectangle.
class _Sweep extends CustomPainter {
  const _Sweep(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(Tk.radiusLg),
    );
    canvas.drawRRect(
      rect,
      Paint()
        ..color = color.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    final metric = (Path()..addRRect(rect)).computeMetrics().first;
    final length = metric.length * 0.18;
    final start = t * metric.length;
    final arc = Path()
      ..addPath(
        metric.extractPath(start, (start + length).clamp(0, metric.length)),
        Offset.zero,
      );
    if (start + length > metric.length) {
      arc.addPath(
        metric.extractPath(0, start + length - metric.length),
        Offset.zero,
      );
    }
    canvas.drawPath(
      arc,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_Sweep old) => old.t != t || old.color != color;
}
