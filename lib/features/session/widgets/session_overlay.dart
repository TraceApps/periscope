import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/periscope_mark.dart';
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
    super.key,
  });

  final SessionStage stage;
  final String hostLabel;
  final String endpoint;

  /// The most specific thing known: a server message, an error.
  final String detail;
  final VoidCallback onReconnect;
  final VoidCallback onClose;
  final VoidCallback? onEdit;

  @override
  State<SessionStateOverlay> createState() => _SessionStateOverlayState();
}

class _SessionStateOverlayState extends State<SessionStateOverlay>
    with SingleTickerProviderStateMixin {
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
    final animate = widget.stage != SessionStage.ended;
    if (animate && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!animate && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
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

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.2),
          radius: 1.1,
          colors: <Color>[
            Color.lerp(c.canvas, ended ? c.danger : c.accent, 0.08)!,
            c.canvas,
          ],
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Tk.s5),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: AnimatedSwitcher(
              duration: Tk.medium,
              child: ended
                  ? _ended(context, c, t, l)
                  : _connecting(context, c, t, l),
            ),
          ),
        ),
      ),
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
        AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) => PeriscopeMark(size: 84, pulse: _pulse.value),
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
          children: <Widget>[
            for (var i = 0; i < steps.length; i++) ...<Widget>[
              if (i > 0)
                Container(
                  width: 28,
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  color: i <= _step ? c.accent : c.border,
                ),
              _Step(label: steps[i], done: i < _step, current: i == _step),
            ],
          ],
        ),
        const SizedBox(height: Tk.s4),
        Text(_stageLabel(l), style: t.bodyMedium, textAlign: TextAlign.center),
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
          child: Icon(Icons.link_off_rounded, size: 30, color: c.danger),
        ),
        const SizedBox(height: Tk.s4),
        Text(
          l.sessionEndedTitle(widget.hostLabel),
          style: t.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Tk.s3),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(Tk.s3),
          decoration: BoxDecoration(
            color: c.mono,
            borderRadius: BorderRadius.circular(Tk.radius),
            border: Border.all(color: c.border),
          ),
          child: SelectableText(
            widget.detail,
            textAlign: TextAlign.center,
            style: monoStyle(context, size: 12, color: c.textSecondary),
          ),
        ),
        const SizedBox(height: Tk.s5),
        Wrap(
          spacing: Tk.s2,
          runSpacing: Tk.s2,
          alignment: WrapAlignment.center,
          children: <Widget>[
            OutlinedButton(
              onPressed: widget.onClose,
              child: Text(l.commonClose),
            ),
            if (widget.onEdit != null)
              OutlinedButton.icon(
                onPressed: widget.onEdit,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(l.sessionEditHost),
              ),
            FilledButton.icon(
              onPressed: widget.onReconnect,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(l.sessionReconnect),
            ),
          ],
        ),
      ],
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
          duration: Tk.medium,
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? c.accent : Colors.transparent,
            border: Border.all(color: color, width: 2),
          ),
          child: done ? Icon(Icons.check, size: 13, color: c.onAccent) : null,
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
      borderRadius: BorderRadius.circular(Tk.radiusXl),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          height: 48,
          padding: const EdgeInsets.only(left: Tk.s4, right: Tk.s1),
          decoration: BoxDecoration(
            color: c.surfaceRaised.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(Tk.radiusXl),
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
                constraints: const BoxConstraints(maxWidth: 180),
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
