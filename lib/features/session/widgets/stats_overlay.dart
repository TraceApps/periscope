import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';

/// One second of a session's measurements.
@immutable
class SessionStats {
  const SessionStats({
    required this.fps,
    required this.kbps,
    this.rttMs,
    this.codec,
    this.width = 0,
    this.height = 0,
    this.lossPermille,
    this.path,
    this.allowedKbps,
    this.fullKbps,
    this.dropped,
    this.gaps,
    this.decodeMs,
  });

  final double fps;
  final int kbps;
  final int? rttMs;
  final String? codec;
  final int width;
  final int height;

  /// Agent sessions only: packets lost, in tenths of a percent, and the way
  /// the session goes ("lan", "internet" or "relay"), and what the network
  /// allows of what the picture would take.
  final int? lossPermille;
  final String? path;
  final int? allowedKbps;
  final int? fullKbps;

  /// Agent sessions: pictures skipped in the last second because the decoder
  /// was behind, and gaps (lost packets) in what arrived.
  final int? dropped;
  final int? gaps;

  /// Agent sessions: how long a picture took to decode, in milliseconds
  /// (the browser viewer's Decode).
  final double? decodeMs;

  double? get lossPercent => lossPermille == null ? null : lossPermille! / 10;

  /// What's wrong, in the first words that fit (null: nothing is). Only
  /// said when the session reports its network.
  String? why(AppLocalizations l) {
    final loss = lossPercent;
    if (loss == null) return null;
    final allowed = allowedKbps;
    final full = fullKbps;
    // In the browser viewer's order: the network first, then this device.
    if (loss > 2) return l.statsWhyLoss;
    if (allowed != null && full != null && allowed < full * 0.6) {
      return l.statsWhyHeld;
    }
    // Pictures arrive but this device can't keep up with them: skipped, or
    // each one longer to decode than a 60 fps frame lasts.
    if ((dropped ?? 0) >= 3 || (decodeMs ?? 0) > 16) return l.statsWhyDecode;
    if ((rttMs ?? 0) > 80) return l.statsWhyRtt;
    if (path == 'relay') return l.statsWhyRelay;
    if (path == 'relay-web') return l.statsWhyRelayWeb;
    return null;
  }
}

/// The last half minute of measurements, newest last.
class StatsHistory extends ValueNotifier<List<SessionStats>> {
  StatsHistory() : super(const <SessionStats>[]);

  static const int keep = 30;

  void add(SessionStats s) {
    final next = <SessionStats>[...value, s];
    value = next.length > keep ? next.sublist(next.length - keep) : next;
  }
}

/// "4.2 Mb/s", "830 kb/s".
String formatKbps(int kbps) => kbps >= 1000
    ? '${(kbps / 1000).toStringAsFixed(kbps >= 10000 ? 0 : 1)} Mb/s'
    : '$kbps kb/s';

/// A round trip in words: under a millisecond on a local network. The web
/// console's is `rttText` in web/src/lib/round-trip.js.
String rttText(int? ms) => ms == null ? '–' : (ms < 1 ? '<1 ms' : '$ms ms');

/// Good to 30 ms, fair to 80 (where [SessionStats.why] starts saying why),
/// poor beyond; the web console's `rttLevel`.
String? rttLevel(int? ms) => ms == null
    ? null
    : ms <= 30
    ? 'good'
    : ms <= 80
    ? 'fair'
    : 'poor';

/// A small see-through panel of how the session is doing: frames a second
/// with a half-minute trace, bandwidth, the network's round trip, and what
/// the picture is encoded with.
class StatsOverlay extends StatelessWidget {
  const StatsOverlay({required this.history, super.key});

  final StatsHistory history;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    return ValueListenableBuilder<List<SessionStats>>(
      valueListenable: history,
      builder: (context, all, _) {
        final now = all.isEmpty ? null : all.last;
        final rtt = now?.rttMs;
        final rttColor = switch (rttLevel(rtt)) {
          'good' => c.reachable,
          'fair' => c.accent,
          'poor' => c.danger,
          _ => c.textFaint,
        };
        final label = TextStyle(
          fontFamily: uiFont,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
          color: c.textSecondary,
        );
        final value = monoStyle(
          context,
          size: 12,
          weight: FontWeight.w600,
          color: c.textPrimary,
        );

        Widget cell(String title, String text, {Color? dot}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(title, style: label),
            const SizedBox(height: 1),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (dot != null) ...<Widget>[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                Text(text, style: value),
              ],
            ),
          ],
        );

        return Semantics(
          container: true,
          label: l.statsTitle,
          // Frosted, so it reads over a white window as well as a dark one.
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Tk.radius),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Container(
                padding: const EdgeInsets.fromLTRB(Tk.s3, Tk.s2, Tk.s3, Tk.s2),
                decoration: BoxDecoration(
                  // The theme's raised surface, as the browser viewer's, so
                  // every status color on it reads in light and dark.
                  color: c.surfaceRaised.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(Tk.radius),
                  border: Border.all(color: c.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        cell(
                          l.statsFps,
                          now == null ? '–' : now.fps.round().toString(),
                        ),
                        const SizedBox(width: Tk.s3),
                        SizedBox(
                          width: 64,
                          height: 22,
                          child: CustomPaint(
                            painter: _Spark(<double>[
                              for (final s in all) s.fps,
                            ], c.accent),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Tk.s2),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        cell(
                          l.statsBandwidth,
                          now == null ? '–' : formatKbps(now.kbps),
                        ),
                        const SizedBox(width: Tk.s3),
                        cell(
                          l.statsLatency,
                          rttText(rtt),
                          dot: rttColor,
                        ),
                      ],
                    ),
                    if (now?.lossPercent case final loss?) ...<Widget>[
                      const SizedBox(height: Tk.s2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          cell(
                            l.statsLoss,
                            '${loss.toStringAsFixed(1)}%',
                            dot: loss > 2
                                ? c.danger
                                : loss > 0.5
                                ? c.accent
                                : c.reachable,
                          ),
                          const SizedBox(width: Tk.s3),
                          cell(
                            l.statsPath,
                            switch (now!.path) {
                              'lan' => l.sessionPathLan,
                              'relay' => l.sessionPathRelay,
                              'relay-web' => l.sessionPathRelayWeb,
                              _ => l.sessionPathInternet,
                            },
                            dot: (now.path ?? '').startsWith('relay')
                                ? c.textSecondary
                                : c.reachable,
                          ),
                        ],
                      ),
                      if (now.dropped case final dropped?) ...<Widget>[
                        const SizedBox(height: Tk.s2),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            cell(
                              l.statsDropped,
                              '$dropped/s',
                              dot: dropped >= 10
                                  ? c.danger
                                  : dropped > 0
                                  ? c.accent
                                  : c.reachable,
                            ),
                            const SizedBox(width: Tk.s3),
                            cell(
                              l.statsGaps,
                              '${now.gaps ?? 0}/s',
                              dot: (now.gaps ?? 0) > 5
                                  ? c.danger
                                  : (now.gaps ?? 0) > 0
                                  ? c.accent
                                  : c.reachable,
                            ),
                          ],
                        ),
                      ],
                      // As the browser viewer's, graded against a 60 fps
                      // frame (16.7 ms). Its Buffer is the browser's own.
                      if (now.decodeMs case final decode?) ...<Widget>[
                        const SizedBox(height: Tk.s2),
                        cell(
                          l.statsDecode,
                          '${decode.toStringAsFixed(1)} ms',
                          dot: decode > 16
                              ? c.danger
                              : decode > 8
                              ? c.accent
                              : c.reachable,
                        ),
                      ],
                      if (now.allowedKbps != null &&
                          now.fullKbps != null &&
                          now.allowedKbps! < now.fullKbps!)
                        Padding(
                          padding: const EdgeInsets.only(top: Tk.s2),
                          child: Text(
                            l.statsAllowed(
                              formatKbps(now.allowedKbps!),
                              formatKbps(now.fullKbps!),
                            ),
                            style: label,
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: Tk.s2),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 220),
                          child: Text(now.why(l) ?? l.statsGood, style: label),
                        ),
                      ),
                    ],
                    if (now != null && (now.codec != null || now.width > 0))
                      Padding(
                        padding: const EdgeInsets.only(top: Tk.s2),
                        child: Text(
                          <String>[
                            ?now.codec,
                            if (now.width > 0) '${now.width}×${now.height}',
                          ].join(' · '),
                          style: label,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Frames a second over the last half minute, as a line with a soft fill.
class _Spark extends CustomPainter {
  const _Spark(this.values, this.color);

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final top = math.max(30.0, values.reduce(math.max));
    final step = size.width / (StatsHistory.keep - 1);
    final start = size.width - step * (values.length - 1);
    Offset at(int i) => Offset(
      start + step * i,
      size.height - (values[i] / top).clamp(0.0, 1.0) * size.height,
    );
    final line = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      line.lineTo(at(i).dx, at(i).dy);
    }
    final fill = Path.from(line)
      ..lineTo(at(values.length - 1).dx, size.height)
      ..lineTo(start, size.height)
      ..close();
    canvas
      ..drawPath(fill, Paint()..color = color.withValues(alpha: 0.18))
      ..drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_Spark old) => old.values != values || old.color != color;
}
