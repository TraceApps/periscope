import 'dart:math' as math;

import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/periscope_mark.dart';
import '../../hosts/model/host_os.dart';
import '../../hosts/ui/os_badge.dart';
import '../../../l10n/l10n.dart';
import '../../../core/widgets/spinner.dart';
import '../../power/restart_wait.dart';

/// Where a session is, for everything before the first picture and after
/// the last.
enum SessionStage {
  tunnel,
  connecting,
  verifying,
  signingIn,
  firstPicture,
  reconnecting,
  /// Restarted through Power: waiting for the computer's new start, then
  /// connecting again by itself (restart_wait.dart).
  restarting,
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
    this.dimOver,
    this.os,
    this.restartPhase,
    this.restartElapsed = 0,
    this.restartSafe = false,
    this.onStopWaiting,
    super.key,
  });

  /// Restarting: where it has got to (the server's phase), the seconds
  /// since it was asked, whether it's Safe Mode, and Stop Waiting.
  final String? restartPhase;
  final int restartElapsed;
  final bool restartSafe;
  final VoidCallback? onStopWaiting;

  /// The desktop as last seen, drawn softly behind while connecting: the
  /// picture on the host's card, carried into its session.
  final Uint8List? backdrop;

  /// Reconnecting over something still shown (a terminal): it stays, grayed
  /// and dimmed toward this color (its background), rather than covered,
  /// as the web console dims its terminal.
  final Color? dimOver;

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
          widget.stage != SessionStage.ended &&
          widget.stage != SessionStage.restarting) {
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
    SessionStage.restarting => l.restartTitle(widget.hostLabel),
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
    final fade = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tk.move;
    if (widget.retrying &&
        !ended &&
        widget.stage != SessionStage.restarting) {
      return _retryingView(context, c, t, l);
    }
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
              child: AnimatedOpacity(
                opacity: ended ? 0.25 : 0.55,
                duration: fade,
                curve: Tk.ease,
                child: Image.memory(
                  backdrop,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
            ),
          // Dimming and tinting toward what happened as the words change,
          // as the web console's state cross-fades.
          AnimatedContainer(
            duration: fade,
            curve: Tk.ease,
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
                  // Connecting giving way to what happened: a cross-fade,
                  // in on ease and out on exit, as the web console's.
                  child: AnimatedSwitcher(
                    duration: fade,
                    switchInCurve: Tk.ease,
                    switchOutCurve: Tk.exitReverse,
                    child: ended
                        ? _ended(context, c, t, l)
                        : widget.stage == SessionStage.restarting
                        ? RestartingView(
                            host: widget.hostLabel,
                            phase: widget.restartPhase,
                            elapsed: widget.restartElapsed,
                            safe: widget.restartSafe,
                            onStop: widget.onStopWaiting ?? widget.onClose,
                          )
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
          if (widget.dimOver case final dim? when backdrop == null)
            // The web's .stale: grayscale, at 45% over its own background.
            BackdropFilter(
              filter: const ColorFilter.matrix(<double>[
                0.2126, 0.7152, 0.0722, 0, 0, //
                0.2126, 0.7152, 0.0722, 0, 0, //
                0.2126, 0.7152, 0.0722, 0, 0, //
                0, 0, 0, 1, 0,
              ]),
              child: ColoredBox(color: dim.withValues(alpha: 0.55)),
            )
          else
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
            child: ReconnectingCard(
              text: widget.detail,
              onCancel: widget.onStopRetrying ?? widget.onClose,
              onNow: counting ? widget.onReconnect : null,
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
              const SizedBox.square(
                dimension: 16,
                child: PsSpinner(strokeWidth: 2),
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
    this.touch = false,
    this.badge,
    super.key,
  });

  final String hostLabel;
  final bool live;

  /// Said beside the name, for as long as it's so (Safe Mode).
  final Widget? badge;
  final List<Widget> actions;

  /// A touch screen's bar: a finger's size.
  final bool touch;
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

  /// Bigger on a touch screen (a finger's size), compact with a mouse so
  /// it covers less of the picture, as the browser viewer's and the web
  /// console's bars.
  static double buttonSize(bool touch) => touch ? Tk.minTap : 36;
  static double iconSize(bool touch) => touch ? 22 : 20;

  Widget _pill(BuildContext context) {
    final c = PsColors.of(context);
    final button = buttonSize(touch);
    // Full-strength icons, the accent while on, on the bar's own rounded
    // squares, as the browsers' bars draw them.
    final style = ButtonStyle(
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? c.textFaint
            : s.contains(WidgetState.selected)
            ? c.accent
            : c.textPrimary,
      ),
      overlayColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.hovered) ||
                s.contains(WidgetState.focused) ||
                s.contains(WidgetState.pressed)
            ? c.surfaceHigh
            : null,
      ),
      minimumSize: WidgetStatePropertyAll<Size>(Size.square(button)),
      fixedSize: WidgetStatePropertyAll<Size>(Size.square(button)),
      padding: const WidgetStatePropertyAll<EdgeInsets>(EdgeInsets.zero),
      iconSize: WidgetStatePropertyAll<double>(iconSize(touch)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: WidgetStatePropertyAll<OutlinedBorder>(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tk.radius)),
      ),
    );
    // Frosted, as the app's always was, with the browsers' 12 px corners.
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Tk.radius),
        boxShadow: Tk.shadowFor(Brightness.dark, Elevation.md),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Tk.radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            padding: const EdgeInsets.all(Tk.s1),
            decoration: BoxDecoration(
              color: c.surfaceRaised.withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(Tk.radius),
              border: Border.all(color: c.borderStrong.withValues(alpha: 0.7)),
            ),
            child: IconButtonTheme(
              data: IconButtonThemeData(style: style),
              child: IconTheme.merge(
                data: IconThemeData(size: iconSize(touch)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const SizedBox(width: 10),
                    // Green once the picture is here; a faint neutral grey
                    // before it, the same on every side.
                    Container(
                      key: const ValueKey<String>('session-bar-dot'),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: live ? c.reachable : c.textFaint,
                      ),
                    ),
                    const SizedBox(width: Tk.s2),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width < 520
                            ? 120
                            : 180,
                      ),
                      child: Text(
                        hostLabel,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: touch ? 15 : 14,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    if (badge case final b?) ...<Widget>[
                      const SizedBox(width: Tk.s2),
                      b,
                    ],
                    const SizedBox(width: Tk.s2),
                    Container(
                      width: 1,
                      height: 22,
                      margin: const EdgeInsets.only(right: 2),
                      color: c.borderStrong,
                    ),
                    for (final a in actions)
                      Padding(
                        padding: const EdgeInsets.only(left: 2),
                        child: a,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The toolbar put away: a band at the top edge, recessed so only a sliver
/// shows, dropping a little under the pointer, in a quiet neutral color
/// (the browser viewer's and the web console's tab).
class SessionBarTab extends StatefulWidget {
  const SessionBarTab({
    required this.onOpen,
    required this.label,
    this.touch = false,
    this.onHover,
    this.onExit,
    super.key,
  });

  final VoidCallback onOpen;
  final String label;

  /// A finger's height to hit.
  final bool touch;
  final void Function(PointerHoverEvent)? onHover;
  final void Function(PointerExitEvent)? onExit;

  /// The band: 76 by 24, sunk 15 above the edge (9 to see), 5 on hover.
  static const double width = 76;
  static const double height = 24;
  static const double sunk = 15;
  static const double hoverSunk = 5;

  @override
  State<SessionBarTab> createState() => _SessionBarTabState();
}

class _SessionBarTabState extends State<SessionBarTab> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tk.quick;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onHover: widget.onHover,
      onExit: (e) {
        setState(() => _hover = false);
        widget.onExit?.call(e);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        child: Semantics(
          button: true,
          label: widget.label,
          child: SizedBox(
            width: widget.touch ? 112 : SessionBarTab.width + Tk.s5,
            height: widget.touch ? Tk.minTap : SessionBarTab.height,
            child: ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                child: AnimatedSlide(
                  duration: motion,
                  curve: const Cubic(0.2, 0.7, 0.2, 1),
                  offset: Offset(
                    0,
                    -(_hover ? SessionBarTab.hoverSunk : SessionBarTab.sunk) /
                        SessionBarTab.height,
                  ),
                  child: Container(
                    key: const ValueKey<String>('session-bar-tab'),
                    width: SessionBarTab.width,
                    height: SessionBarTab.height,
                    decoration: BoxDecoration(
                      color: c.textPrimary.withValues(alpha: 0.55),
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(Tk.radius),
                      ),
                      boxShadow: Tk.shadowFor(Brightness.dark, Elevation.sm),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A dropped connection being made again: what's happening (the countdown,
/// or trying now), Cancel, and Reconnect Now while it waits. Over the
/// picture as it was, grayed; the same card as the browsers'.
class ReconnectingCard extends StatelessWidget {
  const ReconnectingCard({
    required this.text,
    required this.onCancel,
    this.onNow,
    super.key,
  });

  final String text;
  final VoidCallback onCancel;

  /// Cuts the wait short; null while a try is under way (nothing to cut).
  final VoidCallback? onNow;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.all(Tk.s4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.surfaceRaised.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(Tk.radiusLg),
            border: Border.all(color: c.borderStrong),
            boxShadow: Tk.shadowFor(Brightness.dark, Elevation.lg),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s4, Tk.s2, Tk.s2),
            child: Semantics(
              liveRegion: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const SizedBox.square(
                        dimension: 16,
                        child: PsSpinner(strokeWidth: 2),
                      ),
                      const SizedBox(width: Tk.s3),
                      Expanded(
                        child: Text(
                          text,
                          style: TextStyle(
                            fontSize: 15,
                            height: 22 / 15,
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
                        onPressed: onCancel,
                        child: Text(l.commonCancel),
                      ),
                      if (onNow != null)
                        TextButton(
                          onPressed: onNow,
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
    );
  }
}

/// What a session says to the person (saved, copied, couldn't): a pill at
/// the top center, below the toolbar, for 4 s, as the browser viewer and the
/// web console say it. Takes the SnackBar the rest of the app would show,
/// so a word reads the same in and out of a session; once the session has
/// gone, it goes to [fallback] (the app's own messages, at the bottom).
class SessionNotices {
  SessionNotices();

  final ValueNotifier<SnackBar?> current = ValueNotifier<SnackBar?>(null);

  /// The app's messenger, for words said after the session closed.
  ScaffoldMessengerState? fallback;
  bool _gone = false;
  Timer? _timer;
  SnackBar? _said;

  /// Notices that stay until let go (a transfer's progress, with Cancel):
  /// the newest shows whenever nothing else is being said.
  final List<SnackBar> _held = <SnackBar>[];

  void showSnackBar(SnackBar bar) {
    if (_gone) {
      fallback
        ?..hideCurrentSnackBar()
        ..showPsSnackBar(bar);
      return;
    }
    _timer?.cancel();
    _said = bar;
    // A SnackBar's own time: 4 s unless it asked for longer.
    _timer = Timer(bar.duration, hideCurrentSnackBar);
    _refresh();
  }

  /// Takes down what's being said; a held notice comes back.
  void hideCurrentSnackBar() {
    _timer?.cancel();
    _timer = null;
    _said = null;
    _refresh();
  }

  /// Keeps [bar] up until [release] (another word shows over it a moment).
  void hold(SnackBar bar) {
    if (_gone) return;
    _held.add(bar);
    _refresh();
  }

  void release(SnackBar bar) {
    if (_gone) return;
    _held.remove(bar);
    _refresh();
  }

  void _refresh() {
    if (_gone) return;
    current.value = _said ?? _held.lastOrNull;
  }

  /// The session closed: anything said from now on goes to [fallback].
  void dispose() {
    _gone = true;
    _timer?.cancel();
    current.dispose();
  }
}

/// [SessionNotices]' pill, faded and slid in at the top center.
class SessionNoticeView extends StatelessWidget {
  const SessionNoticeView({required this.notices, super.key});

  final SessionNotices notices;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tk.move;
    return ValueListenableBuilder<SnackBar?>(
      valueListenable: notices.current,
      builder: (context, bar, _) {
        final action = bar?.action;
        // A notice that stays a long while can be put away (the viewer's
        // handoff card has the same X).
        final closable = bar?.showCloseIcon ?? false;
        return AnimatedSwitcher(
          duration: motion,
          switchInCurve: Tk.ease,
          switchOutCurve: Tk.exitReverse,
          // Down 8 into place as it fades in, back up as it goes, and a new
          // one crossing the old: the web console's and the viewer's.
          transitionBuilder: (child, a) => AnimatedBuilder(
            animation: a,
            child: child,
            builder: (context, child) => Opacity(
              opacity: a.value,
              child: Transform.translate(
                offset: Offset(0, -8 * (1 - a.value)),
                child: child,
              ),
            ),
          ),
          child: bar == null
              ? const SizedBox.shrink(key: ValueKey<String>('none'))
              : Center(
                  key: ObjectKey(bar),
                  child: IgnorePointer(
                    ignoring: action == null && !closable,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.surfaceRaised.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(Tk.radius),
                          border: Border.all(color: c.borderStrong),
                          boxShadow: Tk.shadowFor(
                            Brightness.dark,
                            Elevation.md,
                          ),
                        ),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            14,
                            Tk.s2,
                            action == null && !closable ? 14 : Tk.s1,
                            Tk.s2,
                          ),
                          child: Semantics(
                            liveRegion: true,
                            container: true,
                            child: Row(
                              key: const ValueKey<String>('session-notice'),
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Flexible(
                                  child: DefaultTextStyle.merge(
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 15,
                                      height: 22 / 15,
                                      color: c.textPrimary,
                                    ),
                                    child: bar.content,
                                  ),
                                ),
                                if (action != null) ...<Widget>[
                                  const SizedBox(width: Tk.s2),
                                  TextButton(
                                    onPressed: () {
                                      notices.hideCurrentSnackBar();
                                      action.onPressed();
                                    },
                                    child: Text(action.label),
                                  ),
                                ],
                                if (closable) ...<Widget>[
                                  const SizedBox(width: Tk.s1),
                                  IconButton(
                                    tooltip: context.l10n.toastDismiss,
                                    visualDensity: VisualDensity.compact,
                                    onPressed: notices.hideCurrentSnackBar,
                                    icon: Icon(
                                      PsIcons.x,
                                      size: 18,
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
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
    // Flutter's rounded rectangle starts low on the left side; an SVG
    // rect (the web console's and the viewer's) starts at the top-left,
    // just past the corner. Start there too, so the light is in the same
    // place at the same moment on every side.
    const r = Tk.radiusLg;
    final svgStart = (size.height - 2 * r) + math.pi * r / 2;
    final start = (t * metric.length + svgStart) % metric.length;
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
