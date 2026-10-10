import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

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
    this.onEdit,
    this.technical,
    this.onWakeAndConnect,
    this.neverConnected = false,
    this.retrying = false,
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

  @override
  void initState() {
    super.initState();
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
    final animate = widget.stage != SessionStage.ended;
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

  /// 0 to 3: how many of Connect, Sign In, Picture are done.
  int get _step => switch (widget.stage) {
    SessionStage.tunnel ||
    SessionStage.connecting ||
    SessionStage.reconnecting => 0,
    SessionStage.verifying || SessionStage.signingIn => 1,
    SessionStage.firstPicture => 2,
    SessionStage.live || SessionStage.ended => 3,
  };

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final ended = widget.stage == SessionStage.ended;

    final backdrop = widget.backdrop;
    if (widget.retrying && !ended) return _retryingView(context, c, t, l);
    return Stack(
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
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        const ColoredBox(color: Colors.black),
        if (backdrop != null)
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
            child: Opacity(
              opacity: 0.4,
              child: Image.memory(
                backdrop,
                fit: BoxFit.contain,
                gaplessPlayback: true,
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
                            onPressed: widget.onClose,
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
    );
  }

  Widget _connecting(
    BuildContext context,
    PsColors c,
    TextTheme t,
    AppLocalizations l,
  ) {
    final steps = <String>[
      l.sessionStepConnect,
      l.sessionStepSignIn,
      l.sessionStepPicture,
    ];
    return Column(
      key: const ValueKey<String>('connecting'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.os case final os?)
          // The machine's own logo, with the same sonar going out from it.
          AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) => CustomPaint(
              painter: _Sonar(_pulse.value, c.accent),
              child: child,
            ),
            child: SizedBox(
              width: 84,
              height: 84,
              child: Center(child: OsBadge(os: os, size: 64)),
            ),
          )
        else
          AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) =>
                PeriscopeMark(size: 84, pulse: _pulse.value),
          ),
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
        const SizedBox(height: Tk.s5),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (var i = 0; i < steps.length; i++) ...<Widget>[
              if (i > 0)
                // Level with the circles' middles.
                Container(
                  width: 28,
                  height: 2,
                  margin: const EdgeInsets.fromLTRB(6, 10, 6, 0),
                  color: i <= _step ? c.accent : c.border,
                ),
              _Step(label: steps[i], done: i < _step, current: i == _step),
            ],
          ],
        ),
        const SizedBox(height: Tk.s4),
        Text(_stageLabel(l), style: t.bodyMedium, textAlign: TextAlign.center),
        if (_slow && widget.stage != SessionStage.verifying)
          Padding(
            padding: const EdgeInsets.only(top: Tk.s3),
            child: Text(
              l.sessionSlowHint,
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
        // What to do next leads; editing the host or leaving sit quietly
        // below.
        Wrap(
          spacing: Tk.s2,
          runSpacing: Tk.s2,
          alignment: WrapAlignment.center,
          children: <Widget>[
            if (widget.onWakeAndConnect case final wake?) ...<Widget>[
              FilledButton.icon(
                onPressed: wake,
                icon: const Icon(PsIcons.lightning, size: 18),
                label: Text(l.hostsWakeAndConnect),
              ),
              OutlinedButton.icon(
                onPressed: widget.onReconnect,
                icon: const Icon(PsIcons.arrowCounterClockwise, size: 18),
                label: Text(
                  widget.neverConnected ? l.commonTryAgain : l.sessionReconnect,
                ),
              ),
            ] else
              FilledButton.icon(
                onPressed: widget.onReconnect,
                icon: const Icon(PsIcons.arrowCounterClockwise, size: 18),
                label: Text(
                  widget.neverConnected ? l.commonTryAgain : l.sessionReconnect,
                ),
              ),
          ],
        ),
        const SizedBox(height: Tk.s2),
        Wrap(
          alignment: WrapAlignment.center,
          children: <Widget>[
            if (widget.onEdit != null)
              TextButton.icon(
                onPressed: widget.onEdit,
                icon: const Icon(PsIcons.pencilSimple, size: 18),
                label: Text(l.sessionEditHost),
              ),
            TextButton(onPressed: widget.onClose, child: Text(l.commonClose)),
          ],
        ),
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

class _Step extends StatelessWidget {
  const _Step({required this.label, required this.done, required this.current});

  final String label;
  final bool done;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final color = done || current ? c.accent : c.textFaint;
    return Column(
      children: <Widget>[
        AnimatedContainer(
          duration: Tk.move,
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? c.accentFill : Colors.transparent,
            border: Border.all(color: color, width: 2),
          ),
          child: done
              ? Icon(PsIcons.check, size: 13, color: c.onAccent)
              : null,
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: current ? c.textPrimary : c.textFaint,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }
}

/// A frosted pill floating over the desktop, holding the session's controls.
class SessionToolbar extends StatelessWidget {
  const SessionToolbar({
    required this.hostLabel,
    required this.live,
    required this.actions,
    super.key,
  });

  final String hostLabel;
  final bool live;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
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

/// Rings going out from the middle, one after another, fading as they go.
class _Sonar extends CustomPainter {
  const _Sonar(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final base = size.shortestSide / 2 - 8;
    for (final phase in <double>[0, 0.5]) {
      final p = (t + phase) % 1;
      canvas.drawCircle(
        center,
        base + p * 26,
        Paint()
          ..color = color.withValues(alpha: (1 - p) * 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_Sonar old) => old.t != t || old.color != color;
}
