import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/session/session_media.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));

  test('frame pacing steps through the browser viewer\'s choices', () {
    expect(FramePacing.parse('lowest').ms, 0);
    expect(FramePacing.parse('balanced').ms, 30);
    expect(FramePacing.parse('smooth').ms, 150);
    expect(FramePacing.parse('nonsense'), FramePacing.lowest);
    expect(FramePacing.lowest.next, FramePacing.balanced);
    expect(FramePacing.balanced.next, FramePacing.smooth);
    expect(FramePacing.smooth.next, FramePacing.lowest);
    // The viewer's words.
    expect(
      l.sessionFramePacing(FramePacing.lowest.label(l)),
      'Frame Pacing: Lowest Latency',
    );
    expect(FramePacing.balanced.label(l), 'Balanced');
    expect(FramePacing.smooth.label(l), 'Smoothest');
    expect(
      FramePacing.balanced.about(l),
      'A couple of frames of cushion against a bumpy network.',
    );
  });

  test('the video preference steps Automatic, H.264, H.265', () {
    expect(VideoPref.parse('auto'), VideoPref.auto);
    expect(VideoPref.parse('h265'), VideoPref.h265);
    expect(VideoPref.parse('av1'), VideoPref.h264);
    expect(VideoPref.auto.next, VideoPref.h264);
    expect(VideoPref.h264.next, VideoPref.h265);
    expect(VideoPref.h265.next, VideoPref.auto);
    expect(l.sessionVideo(VideoPref.auto.label(l)), 'Video: Automatic');
    expect(VideoPref.h264.label(l), 'H.264');
    expect(VideoPref.h265.label(l), 'H.265');
    expect(VideoPref.h264.about(l), 'Works everywhere.');
  });

  test('a stop while a recording starts wins, and a second Record then '
      'does nothing, as the browser viewer\'s', () async {
    // As the screen: its file's place found, then the recorder started.
    final start = RecordingStart();
    final log = <String>[];
    var place = Completer<String>();
    var begun = Completer<void>();
    Future<String?> run() => start.run<String>(
      () => place.future,
      (p) {
        log.add('begin $p');
        return begun.future;
      },
      (p) async => log.add('undo $p'),
    );

    // The session ends while the file's place is found: never begun.
    var going = run();
    expect(start.starting, isTrue);
    expect(await run(), isNull, reason: 'a second Record does nothing');
    expect(start.stop(), isTrue, reason: 'nothing else to stop');
    place.complete('a.mp4');
    expect(await going, isNull);
    expect(log, isEmpty);
    expect(start.starting, isFalse);

    // It ends while the recorder starts: stopped at once, its file taken back.
    place = Completer<String>();
    going = run();
    place.complete('b.mp4');
    await Future<void>.delayed(Duration.zero);
    expect(log, <String>['begin b.mp4']);
    expect(start.stop(), isTrue);
    begun.complete();
    expect(await going, isNull);
    expect(log, <String>['begin b.mp4', 'undo b.mp4']);

    // Unstopped: it records, and a stop then is the recording's own.
    place = Completer<String>()..complete('c.mp4');
    begun = Completer<void>()..complete();
    expect(await run(), 'c.mp4');
    expect(start.stop(), isFalse);
    expect(log.last, 'begin c.mp4');
  });

  test('a recording\'s time and file name read as the browser\'s', () {
    expect(recordedFor(Duration.zero), '0:00');
    expect(recordedFor(const Duration(seconds: 7)), '0:07');
    expect(recordedFor(const Duration(minutes: 12, seconds: 30)), '12:30');
    expect(recordedFor(const Duration(minutes: 75, seconds: 2)), '75:02');
    expect(
      recordingName('Office', DateTime(2026, 10, 3, 14, 5, 9)),
      'Office 2026-10-03-14-05-09.mp4',
    );
  });

  test('Send Microphone says whether it is on, muted or waiting', () {
    expect(
      microphoneTooltip(l, muted: false, open: true),
      'Send Microphone (On)',
    );
    expect(
      microphoneTooltip(l, muted: true, open: true),
      'Send Microphone (Muted)',
    );
    expect(
      microphoneTooltip(l, muted: false, open: false),
      'Send Microphone (Waiting for the Computer to Ask)',
    );
    // Asked for, and this device's couldn't be opened: as the web says it.
    expect(
      microphoneTooltip(l, muted: false, open: false, failed: true),
      'No microphone could be opened.',
    );
    // Open after all (another try worked): on.
    expect(
      microphoneTooltip(l, muted: false, open: true, failed: true),
      'Send Microphone (On)',
    );
  });

  test('the menu items carry the web\'s labels', () {
    expect(l.sessionRecordSession, 'Record Session');
    expect(l.sessionStopRecording, 'Stop Recording');
    expect(l.sessionCopyRemoteClipboard, "Copy the Computer's Clipboard");
  });

  testWidgets('the recording badge shows how long it has run', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: RecordingBadge(elapsed: Duration(minutes: 1, seconds: 5)),
        ),
      ),
    );
    expect(find.text('Recording 1:05'), findsOneWidget);
  });
}
