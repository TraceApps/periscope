import 'package:flutter/material.dart';

import '../../core/file_names.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';

/// Frame Pacing for Periscope computers, as the browser viewer's (its More
/// menu cycles them in this order): how long a picture may wait before it's
/// shown, to even out a bumpy network. Game Mode always means the least
/// delay. Kept per device, as the viewer keeps it per browser.
enum FramePacing {
  lowest(0),
  balanced(30),
  smooth(150);

  const FramePacing(this.ms);

  /// The cushion, in milliseconds.
  final int ms;

  static FramePacing parse(String name) => FramePacing.values.firstWhere(
    (p) => p.name == name,
    orElse: () => FramePacing.lowest,
  );

  /// The one after this, as the menu item steps through them.
  FramePacing get next => values[(index + 1) % values.length];

  String label(AppLocalizations l) => switch (this) {
    FramePacing.lowest => l.pacingLowest,
    FramePacing.balanced => l.pacingBalanced,
    FramePacing.smooth => l.pacingSmooth,
  };

  String about(AppLocalizations l) => switch (this) {
    FramePacing.lowest => l.pacingLowestAbout,
    FramePacing.balanced => l.pacingBalancedAbout,
    FramePacing.smooth => l.pacingSmoothAbout,
  };
}

/// The video codec to ask a Periscope computer for, as the browser
/// viewer's Video item (in its order): Automatic (H.265 where both ends do
/// it), H.264, or H.265. Stored as the setting's "auto", "h264", "h265".
enum VideoPref {
  auto,
  h264,
  h265;

  static VideoPref parse(String name) => VideoPref.values.firstWhere(
    (p) => p.name == name,
    orElse: () => VideoPref.h264,
  );

  VideoPref get next => values[(index + 1) % values.length];

  String label(AppLocalizations l) => switch (this) {
    VideoPref.auto => l.videoAutomatic,
    VideoPref.h264 => l.settingsVideoCodecH264,
    VideoPref.h265 => l.settingsVideoCodecH265,
  };

  String about(AppLocalizations l) => switch (this) {
    VideoPref.auto => l.videoAutomaticAbout,
    VideoPref.h264 => l.videoH264About,
    VideoPref.h265 => l.videoH265About,
  };
}

/// How long a recording has run, as the REC badge shows it: "0:07",
/// "12:30", "75:02".
String recordedFor(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// A recording's file name: the computer's name and when it started, as the
/// browser names its recordings ("Office 2026-10-03-14-05-09.mp4").
String recordingName(String host, DateTime started) {
  String two(int n) => n.toString().padLeft(2, '0');
  final s = started;
  // A name that's one file, wherever it's saved (a host label can hold
  // a slash or a colon).
  final name = labelFileName(host);
  return '$name ${s.year}-${two(s.month)}-${two(s.day)}-'
      '${two(s.hour)}-${two(s.minute)}-${two(s.second)}.mp4';
}

/// A recording's start, which takes a moment (its file's place found, the
/// recorder started): a second Record meanwhile does nothing, and a stop
/// that comes meanwhile (the session ending, the screen closing) wins, as
/// the browser viewer's startRecording.
class RecordingStart {
  bool _starting = false;
  bool _stopped = false;

  /// Whether a start is under way.
  bool get starting => _starting;

  /// A stop: true when a start was under way, which then gives up (and
  /// there is nothing else to stop).
  bool stop() {
    if (_starting) _stopped = true;
    return _starting;
  }

  /// [prepare] (where it goes), then [begin] with it, unless a stop came
  /// meanwhile; one that comes during [begin] has [undo] take it back. What
  /// [prepare] gave once it's recording; null when it isn't (one was
  /// starting already, or it was stopped). [begin]'s error is thrown.
  Future<T?> run<T extends Object>(
    Future<T> Function() prepare,
    Future<void> Function(T what) begin,
    Future<void> Function(T what) undo,
  ) async {
    if (_starting) return null;
    _starting = true;
    _stopped = false;
    try {
      final what = await prepare();
      if (_stopped) return null;
      await begin(what);
      if (_stopped) {
        await undo(what);
        return null;
      }
      return what;
    } finally {
      _starting = false;
    }
  }
}

/// Send Microphone's tooltip, as the web desktop page's: muted here, on
/// (the computer asked and is listening), or waiting for it to ask.
String microphoneTooltip(
  AppLocalizations l, {
  required bool muted,
  required bool open,
  bool failed = false,
}) => muted
    ? l.sessionMicMuted
    : open
    ? l.sessionMicOn
    // Asked for, and this device's couldn't be opened (as the web's says).
    : failed
    ? l.sessionMicUnavailable
    : l.sessionMicWaiting;

/// The badge in the corner while a session is being recorded: "● REC 1:05".
class RecordingBadge extends StatelessWidget {
  const RecordingBadge({required this.elapsed, super.key});

  final Duration elapsed;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: c.surfaceRaised.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: c.danger.withValues(alpha: 0.45)),
        ),
        // A recording dot, then the words: not a capitals label. The web
        // console and the browser viewer show the same.
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: c.danger,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              AppLocalizations.of(context)
                  .sessionRecordingBadge(recordedFor(elapsed)),
              style: TextStyle(
                fontFamily: uiFont,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: c.danger,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Recorded": this session is recorded by the computer and kept on the
/// Periscope Server (Record Sessions), for as long as it lasts. A dot and
/// the word, beside [RecordingBadge] when both are so, as the web console
/// and the browser viewer show it; what it means on hover.
class RecordedBadge extends StatelessWidget {
  const RecordedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = AppLocalizations.of(context);
    return Tooltip(
      message: l.sessionRecordedTip,
      child: Semantics(
        label: l.sessionRecordedTip,
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: c.surfaceRaised.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: c.danger.withValues(alpha: 0.45)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: c.danger, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                l.sessionRecordedBadge,
                style: TextStyle(
                  fontFamily: uiFont,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.danger,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
