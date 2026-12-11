import 'dart:async';

import 'package:periscope/core/theme/ps_icons.g.dart';

import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/spinner.dart';
import '../../l10n/l10n.dart';
import '../server/periscope_server.dart';

/// Restart and Reconnect: what the "Restarting" page and a computer's card
/// show while it restarts, as the web console's restart.js and the browser
/// viewer's `<restart-logic>` block (one set of cases for all three:
/// design/restart-cases.json). The server decides where it has got to
/// (restart.rs: shutting_down, starting, back, late); this only words it.

/// One of the three steps (Shutting down, Starting up, Connecting again).
enum RestartStep { done, now, todo }

/// Each step for the server's [phase].
List<RestartStep> restartSteps(String? phase) => switch (phase) {
  'back' => const <RestartStep>[
    RestartStep.done,
    RestartStep.done,
    RestartStep.now,
  ],
  'starting' || 'late' => const <RestartStep>[
    RestartStep.done,
    RestartStep.now,
    RestartStep.todo,
  ],
  _ => const <RestartStep>[RestartStep.now, RestartStep.todo, RestartStep.todo],
};

/// [seconds] as the page counts it: "0:48", "5:00".
String restartClock(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// The seconds to show: the server's [elapsed] when read at [readAt] (ms),
/// counted on to [now] (ms), never back.
int restartElapsed(int elapsed, int readAt, int now) =>
    elapsed + (now > readAt ? (now - readAt) ~/ 1000 : 0);

/// Power's tiles for one of the server's computers through its own agent,
/// in order: Sleep, Restart (Restart Normally in Safe Mode), Restart in
/// Safe Mode (where its agent says it can, and not again from Safe Mode),
/// Shut Down; Restart alone from a service agent before Power. The web
/// console's agentPowerTiles.
List<String> agentPowerTiles({
  required bool online,
  required bool power,
  String? runsAs,
  bool safeBoot = false,
  bool safeMode = false,
}) {
  if (!online) return const <String>[];
  if (!power) {
    return runsAs == 'service' ? const <String>['restart'] : const <String>[];
  }
  if (safeMode) return const <String>['sleep', 'restart_normally', 'shutdown'];
  return safeBoot
      ? const <String>['sleep', 'restart', 'restart_safe', 'shutdown']
      : const <String>['sleep', 'restart', 'shutdown'];
}

/// Still on its way: neither back nor late.
bool restartWaiting(Map<String, Object?>? restart) =>
    restart != null &&
    (restart['phase'] == 'shutting_down' || restart['phase'] == 'starting');

/// Where a watched restart has got to, from the computer's listing: the
/// server's [restart] phase, or once the server has let it go (`restart`
/// null), back if the computer is [online] and late if not.
String? restartPhaseNow(Map<String, Object?>? restart, {required bool online}) =>
    restart == null ? (online ? 'back' : 'late') : restart['phase'] as String?;

/// Where a restart of computer [deviceId] has got to, read from the server
/// every [every] until it's back or late (or [stop]ped): the phase, the
/// seconds since it was asked (counting on between reads), and whether
/// it's Safe Mode.
class RestartWatch extends ChangeNotifier {
  RestartWatch(
    this.server,
    this.deviceId, {
    Map<String, Object?>? first,
    this.every = const Duration(seconds: 2),
  }) {
    if (first != null) _take(first);
    _timer = Timer.periodic(every, (_) => unawaited(_read()));
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_stopped) notifyListeners();
    });
    unawaited(_read());
  }

  final PeriscopeServer server;
  final int deviceId;
  final Duration every;
  Timer? _timer;
  Timer? _clock;
  bool _stopped = false;

  /// shutting_down, starting, back or late; null before the first word.
  String? phase;

  /// Restart in Safe Mode.
  bool safe = false;

  /// Back in Safe Mode (the computer says so once it's back).
  bool safeMode = false;

  int _elapsed = 0;
  int _readAt = DateTime.now().millisecondsSinceEpoch;

  /// Seconds since it was asked, as the page shows them.
  int get elapsed =>
      restartElapsed(_elapsed, _readAt, DateTime.now().millisecondsSinceEpoch);

  bool get back => phase == 'back';
  bool get late => phase == 'late';

  void _take(Map<String, Object?> r) {
    phase = r['phase'] as String? ?? phase;
    safe = r['safe'] == true;
    _elapsed = (r['elapsed'] as num?)?.toInt() ?? _elapsed;
    _readAt = DateTime.now().millisecondsSinceEpoch;
  }

  Future<void> _read() async {
    if (_stopped) return;
    try {
      final d = await server.api('GET', '/devices/$deviceId');
      if (_stopped || d is! Map) return;
      safeMode = d['safe_mode'] == true;
      final r = (d['restart'] as Map?)?.cast<String, Object?>();
      // Forgotten by the server (half an hour on): no longer watched.
      if (r == null) {
        phase = restartPhaseNow(null, online: d['online'] == true);
      } else {
        _take(r);
      }
    } on Object {
      // The server may be the computer restarting, or unreachable for a
      // moment: the next read says.
      return;
    }
    if (back || late) _timer?.cancel();
    notifyListeners();
  }

  /// No longer watched.
  void stop() {
    _stopped = true;
    _timer?.cancel();
    _clock?.cancel();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

/// The "Restarting {host}" page: a turning ring, how long it's been, the
/// three steps, and Stop Waiting. The session shows it over the last
/// picture; the browser viewer and the web console show the same.
class RestartingView extends StatefulWidget {
  const RestartingView({
    required this.host,
    required this.phase,
    required this.elapsed,
    required this.onStop,
    this.safe = false,
    super.key,
  });

  final String host;
  final String? phase;
  final int elapsed;
  final bool safe;
  final VoidCallback onStop;

  @override
  State<RestartingView> createState() => _RestartingViewState();
}

class _RestartingViewState extends State<RestartingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn.stop();
    } else if (!_turn.isAnimating) {
      unawaited(_turn.repeat());
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final steps = restartSteps(widget.phase);
    final words = <String>[
      l.restartStepDown,
      l.restartStepUp,
      l.restartStepConnect,
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Column(
        key: const ValueKey<String>('restarting'),
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          RotationTransition(
            turns: _turn,
            child: CustomPaint(
              size: const Size.square(72),
              painter: _Ring(track: c.borderStrong, arc: c.accent),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            widget.safe
                ? l.restartSafeTitle(widget.host)
                : l.restartTitle(widget.host),
            style: t.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Tk.s1),
          Semantics(
            liveRegion: true,
            child: Text(
              '${l.restartBody} ${restartClock(widget.elapsed)}',
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: Tk.s5),
          SizedBox(
            width: 280,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : Tk.s2),
                    child: _StepRow(step: steps[i], text: words[i]),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Tk.s5),
          OutlinedButton(
            onPressed: widget.onStop,
            child: Text(l.restartStopWaiting),
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.text});

  final RestartStep step;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final Widget dot = switch (step) {
      RestartStep.done => Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(color: c.reachable, shape: BoxShape.circle),
      ),
      RestartStep.now => SizedBox.square(
        dimension: 16,
        child: const PsSpinner(strokeWidth: 2),
      ),
      RestartStep.todo => Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: c.borderStrong, width: 2),
        ),
      ),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        dot,
        const SizedBox(width: 10),
        Text(
          text,
          style: t.bodyMedium?.copyWith(
            color: switch (step) {
              RestartStep.done => c.textSecondary,
              RestartStep.now => c.textPrimary,
              RestartStep.todo => c.textFaint,
            },
          ),
        ),
      ],
    );
  }
}

class _Ring extends CustomPainter {
  _Ring({required this.track, required this.arc});

  final Color track;
  final Color arc;

  @override
  void paint(Canvas canvas, Size size) {
    const w = 3.0;
    final rect = (Offset.zero & size).deflate(w / 2);
    canvas.drawOval(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..color = track,
    );
    // The top quarter in the accent, as the design's border-top-color.
    canvas.drawArc(
      rect,
      -3 * 3.141592653589793 / 4,
      3.141592653589793 / 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..color = arc,
    );
  }

  @override
  bool shouldRepaint(_Ring old) => old.track != track || old.arc != arc;
}

/// "Safe Mode", in the session bar beside the computer's name for as long
/// as it's in Safe Mode; a tap opens Power (Restart Normally). The browser
/// viewer's bar shows the same.
class SafeModeChip extends StatelessWidget {
  const SafeModeChip({required this.host, this.onTap, super.key});

  final String host;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    // A phone's bar has room for the icon only (the tip says the rest), as
    // the browser viewer's.
    final narrow = MediaQuery.sizeOf(context).width < 520;
    return Tooltip(
      message: l.safeModeTip(host),
      child: Material(
        color: c.accentMuted,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: narrow
                ? const EdgeInsets.all(5)
                : const EdgeInsets.fromLTRB(8, 4, 10, 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  PsIcons.toolbox,
                  size: 14,
                  color: c.accent,
                  semanticLabel: narrow ? l.safeModeChip : null,
                ),
                if (!narrow) ...<Widget>[
                  const SizedBox(width: 6),
                  Text(
                    l.safeModeChip,
                    style: TextStyle(
                      fontSize: 12,
                      height: 16 / 12,
                      fontWeight: FontWeight.w600,
                      color: c.accent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A computer's card while it restarts: "Restarting: Starting up"; null
/// when it isn't on its way (back, late or not restarting).
String? restartCardText(AppLocalizations l, Map<String, Object?>? restart) {
  if (!restartWaiting(restart)) return null;
  final step = restart!['phase'] == 'starting'
      ? l.restartStepUp
      : l.restartStepDown;
  return '${l.restartCard}: $step';
}

/// A computer's page while it restarts (the web console's page says the
/// same): the steps as they go, how long it's been, and, once it's back,
/// Connect; late, what may be the matter.
class RestartBanner extends StatelessWidget {
  const RestartBanner({
    required this.host,
    required this.restart,
    this.onConnect,
    super.key,
  });

  final String host;
  final Map<String, Object?> restart;
  final VoidCallback? onConnect;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final phase = restart['phase'] as String?;
    final safe = restart['safe'] == true;
    final elapsed = (restart['elapsed'] as num?)?.toInt() ?? 0;
    final steps = restartSteps(phase);
    final words = <String>[
      l.restartStepDown,
      l.restartStepUp,
      l.restartStepConnect,
    ];
    final Widget body;
    if (phase == 'back') {
      body = Row(
        children: <Widget>[
          Icon(PsIcons.checkCircle, color: c.reachable, size: 22),
          const SizedBox(width: Tk.s3),
          Expanded(child: Text(l.restartBack(host), style: t.bodyMedium)),
          if (onConnect != null)
            FilledButton(onPressed: onConnect, child: Text(l.commonConnect)),
        ],
      );
    } else if (phase == 'late') {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(PsIcons.warningCircle, color: c.textSecondary, size: 22),
          const SizedBox(width: Tk.s3),
          Expanded(child: Text(l.restartLate(host), style: t.bodyMedium)),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const SizedBox.square(
                dimension: 18,
                child: PsSpinner(strokeWidth: 2),
              ),
              const SizedBox(width: Tk.s3),
              Expanded(
                child: Text(
                  safe ? l.restartSafeTitle(host) : l.restartTitle(host),
                  style: t.titleSmall,
                ),
              ),
              Text(
                restartClock(elapsed),
                style: t.bodySmall?.copyWith(color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: Tk.s3),
          Wrap(
            spacing: Tk.s4,
            runSpacing: Tk.s2,
            children: <Widget>[
              // Connecting is the session's step, not the page's.
              for (var i = 0; i < 2; i++)
                _StepRow(step: steps[i], text: words[i]),
            ],
          ),
        ],
      );
    }
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(Tk.s4),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: BorderRadius.circular(Tk.radius),
          border: Border.all(color: c.border),
        ),
        child: body,
      ),
    );
  }
}
