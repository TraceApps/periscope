import 'dart:async';

import 'package:periscope/core/widgets/adaptive.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/ps_icons.g.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../../hosts/model/host.dart';
import '../../wake/wake_sender.dart' show routerOutput;
import '../periscope_server.dart';
import 'about_facts.dart';
import 'ping_output.dart';
import '../../../core/widgets/spinner.dart';
import '../../../core/widgets/dialog_motion.dart';

/// A computer's response times, the last hour (one per server ping), as a
/// line; a ping never answered is a mark in the danger color at the foot.
/// The web console's ResponseChart draws the same.
class ResponseChart extends StatelessWidget {
  const ResponseChart({required this.samples, super.key});

  final List<(int, double?)> samples;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: SizedBox(
        height: 36,
        width: double.infinity,
        child: CustomPaint(
          painter: _ChartPainter(samples, c.reachable, c.danger),
        ),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.samples, this.line, this.lost);

  final List<(int, double?)> samples;
  final Color line;
  final Color lost;

  @override
  void paint(Canvas canvas, Size size) {
    final got = samples.map((s) => s.$2).whereType<double>();
    final top = math.max(10, got.isEmpty ? 0 : got.reduce(math.max)) * 1.15;
    final step = samples.length > 1 ? size.width / (samples.length - 1) : 0.0;
    double y(double ms) => size.height - 2 - ms / top * (size.height - 4);
    final path = Path();
    var pen = false;
    final mark = Paint()..color = lost;
    for (final (i, s) in samples.indexed) {
      final x = i * step;
      if (s.$2 case final ms?) {
        pen ? path.lineTo(x, y(ms)) : path.moveTo(x, y(ms));
        pen = true;
      } else {
        canvas.drawRect(Rect.fromLTWH(x - 1, size.height - 6, 2, 6), mark);
        pen = false;
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_ChartPainter old) => old.samples != samples;
}

/// Ping on a computer's page: ten pings through its connection to the
/// server, then each one's time, the lowest, average and highest, and how
/// many were lost. The web console's PingDialog is the same.
Future<void> showPing(
  BuildContext context,
  PeriscopeServer server,
  int id,
  String name,
) => showPsDialog<void>(
  context: context,
  builder: (_) => _PingDialog(server: server, id: id, name: name),
);

class _PingDialog extends StatefulWidget {
  const _PingDialog({
    required this.server,
    required this.id,
    required this.name,
  });

  final PeriscopeServer server;
  final int id;
  final String name;

  @override
  State<_PingDialog> createState() => _PingDialogState();
}

class _PingDialogState extends State<_PingDialog> {
  List<double?>? _replies;
  String? _error;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _error = null;
      _replies = null;
    });
    try {
      final r =
          await widget.server.api('POST', '/devices/${widget.id}/ping') as Map;
      if (!mounted) return;
      setState(() {
        _replies = <double?>[
          for (final x in (r['replies'] as List? ?? const <Object?>[]))
            (x as num?)?.toDouble(),
        ];
        _running = false;
      });
    } on ServerException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _running = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final replies = _replies;
    final top = replies == null
        ? 1.0
        : math.max(1.0, replies.whereType<double>().fold(0.0, math.max));
    final (summary, lost) = replies == null
        ? (null, '')
        : pingSummary(replies, l);
    return AlertDialog(
      title: Text(l.pingTitle(widget.name)),
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              l.pingBody,
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: Tk.s4),
            if (_running)
              Row(
                children: <Widget>[
                  const SizedBox.square(
                    dimension: 18,
                    child: PsSpinner(strokeWidth: 2),
                  ),
                  const SizedBox(width: Tk.s2),
                  Text(l.pingRunning),
                ],
              )
            else if (_error case final error?)
              Text(error, style: t.bodyMedium?.copyWith(color: c.danger))
            else if (replies != null) ...<Widget>[
              SizedBox(
                height: 120,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    for (final r in replies)
                      Expanded(
                        child: Tooltip(
                          message: msText(r, l),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: <Widget>[
                                Flexible(
                                  child: FractionallySizedBox(
                                    heightFactor: r == null
                                        ? 1
                                        : math.max(0.06, r / top),
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        maxWidth: 22,
                                      ),
                                      decoration: BoxDecoration(
                                        color: r == null
                                            ? c.danger.withValues(alpha: 0.35)
                                            : c.reachable,
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              top: Radius.circular(3),
                                            ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  r == null ? '' : msNumber(r),
                                  maxLines: 1,
                                  overflow: TextOverflow.fade,
                                  softWrap: false,
                                  style: t.labelSmall?.copyWith(
                                    color: c.textFaint,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: Tk.s3),
              Semantics(
                liveRegion: true,
                child: Text(
                  summary ?? l.pingNoAnswers,
                  style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                lost,
                style: t.bodyMedium?.copyWith(
                  color: replies.contains(null) ? c.danger : c.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonClose),
        ),
        FilledButton.icon(
          onPressed: _running ? null : () => unawaited(_run()),
          icon: const Icon(PsIcons.arrowCounterClockwise, size: 18),
          label: Text(l.pingAgain),
        ),
      ],
    );
  }
}

/// Check From the Network, for a computer that's offline here: something on
/// its network pings [address] (its Wake Through, a computer there, or a
/// Wake Router, in a wake's order, your own computers only). A router whose sign-in the server
/// doesn't have is used from this device, signed in as it's saved here, as
/// a wake through it is. The web console's check is the same.
Future<void> showProbe(
  BuildContext context,
  PeriscopeServer server,
  int id,
  String name,
  String address,
  List<Host> Function() hosts,
) => showPsDialog<void>(
  context: context,
  builder: (_) => _ProbeDialog(
    server: server,
    id: id,
    name: name,
    address: address,
    hosts: hosts,
  ),
);

class _ProbeDialog extends StatefulWidget {
  const _ProbeDialog({
    required this.server,
    required this.id,
    required this.name,
    required this.address,
    required this.hosts,
  });

  final PeriscopeServer server;
  final int id;
  final String name;
  final String address;
  final List<Host> Function() hosts;

  @override
  State<_ProbeDialog> createState() => _ProbeDialogState();
}

class _ProbeDialogState extends State<_ProbeDialog> {
  /// (via, address, replies) once checked.
  (String, String, List<double?>)? _result;
  String? _error;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _error = null;
      _result = null;
    });
    List<double?> read(Object? x) => <double?>[
      for (final r in (x as List? ?? const <Object?>[]))
        (r as num?)?.toDouble(),
    ];
    try {
      final r = await widget.server.api(
        'POST',
        '/devices/${widget.id}/probe',
        body: const <String, Object>{},
      ) as Map;
      if (r['ask'] != null) {
        // The server can't sign in to the router: this device can, as
        // it's saved here.
        if (!mounted) return;
        final l = context.l10n;
        final via = '${r['via'] ?? ''}';
        final router = widget
            .hosts()
            .where((h) => h.id == r['router'])
            .firstOrNull;
        if (router == null) throw ServerException(l.probeRouterNotHere(via));
        if (!mounted) return;
        var out = await routerOutput(
          context,
          router,
          routerPingCommand(widget.address),
        );
        if (out != null && !pingRan(out) && mounted) {
          out = await routerOutput(
            context,
            router,
            windowsPingCommand(widget.address),
          );
        }
        if (out == null) {
          throw ServerException(l.probeRouterUnreachable(router.label));
        }
        if (!pingRan(out)) {
          throw ServerException(l.probeRouterNoPing(router.label));
        }
        _result = (router.label, widget.address, pingReplies(out, 4));
      } else {
        _result = ('${r['via']}', '${r['address']}', read(r['replies']));
      }
    } on ServerException catch (e) {
      _error = e.message;
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final result = _result;
    final answered = result != null && result.$3.any((r) => r != null);
    final (summary, lost) = result == null
        ? (null, '')
        : pingSummary(result.$3, l);
    return AlertDialog(
      title: Text(l.probeTitle(widget.name)),
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              l.probeBody(widget.address),
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: Tk.s4),
            if (_running)
              Row(
                children: <Widget>[
                  const SizedBox.square(
                    dimension: 18,
                    child: PsSpinner(strokeWidth: 2),
                  ),
                  const SizedBox(width: Tk.s2),
                  Text(l.probeRunning),
                ],
              )
            else if (_error case final error?)
              Text(error, style: t.bodyMedium?.copyWith(color: c.danger))
            else if (result != null)
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      answered ? PsIcons.checkCircle : PsIcons.warning,
                      color: answered ? c.reachable : c.accent,
                    ),
                    const SizedBox(width: Tk.s3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            answered
                                ? l.probeAnswered(result.$1, result.$2)
                                : l.probeSilent(result.$1, result.$2),
                            style: t.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (answered && summary != null)
                            Text(
                              '$summary, ${lost.toLowerCase()}',
                              style: t.bodyMedium,
                            ),
                          Text(
                            answered ? l.probeAnsweredHint : l.probeSilentHint,
                            style: t.bodyMedium?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonClose),
        ),
        FilledButton.icon(
          onPressed: _running ? null : () => unawaited(_run()),
          icon: const Icon(PsIcons.arrowCounterClockwise, size: 18),
          label: Text(l.probeAgain),
        ),
      ],
    );
  }
}
