import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/session/widgets/session_overlay.dart';
import 'package:periscope/features/files/transfer_cancel.dart';
import 'package:periscope/features/files/transfer_notice.dart';

void main() {
  late SessionNotices messenger;

  // The session's notices: the pill below its toolbar.
  Future<void> pumpHost(WidgetTester tester) async {
    messenger = SessionNotices();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(body: SessionNoticeView(notices: messenger)),
      ),
    );
  }

  // Progress and Cancel can't be lost while a transfer runs: another notice
  // takes its turn, then it comes back, as the viewer's notice does.
  testWidgets('another notice takes its turn, then progress comes back', (
    tester,
  ) async {
    await pumpHost(tester);
    final cancel = TransferCancel();
    final notice = TransferNotice(
      messenger,
      text: 'Sending to Desk: 0%',
      cancel: cancel,
      cancelLabel: 'Cancel',
    );
    await tester.pumpAndSettle();
    expect(find.text('Sending to Desk: 0%'), findsOneWidget);

    // Another part of the screen says something, the usual way.
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Copied')));
    notice.text = 'Sending to Desk: 40%';
    await tester.pumpAndSettle();
    expect(find.text('Copied'), findsOneWidget);
    expect(find.text('Sending to Desk: 40%'), findsNothing);

    // Its turn over: progress is back, with Cancel.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Sending to Desk: 40%'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    expect(cancel.cancelled, isTrue);

    notice.end();
    await tester.pumpAndSettle();
    expect(find.text('Sending to Desk: 40%'), findsNothing);
  });

  // A second transfer while one runs: its progress and Cancel show at once
  // (not after the first is done), and the first comes back after.
  testWidgets('a second transfer comes in front, the first after it', (
    tester,
  ) async {
    await pumpHost(tester);
    final first = TransferNotice(
      messenger,
      text: 'Sending a.txt: 10%',
      cancel: TransferCancel(),
      cancelLabel: 'Cancel',
    );
    await tester.pumpAndSettle();
    final second = TransferNotice(
      messenger,
      text: 'Saving 1 of 2',
      cancel: TransferCancel(),
      cancelLabel: 'Cancel',
    );
    await tester.pumpAndSettle();
    expect(find.text('Saving 1 of 2'), findsOneWidget);
    expect(find.text('Sending a.txt: 10%'), findsNothing);

    first.text = 'Sending a.txt: 60%';
    second.end();
    await tester.pumpAndSettle();
    expect(find.text('Saving 1 of 2'), findsNothing);
    expect(find.text('Sending a.txt: 60%'), findsOneWidget);
    first.end();
    await tester.pumpAndSettle();
    expect(find.text('Sending a.txt: 60%'), findsNothing);
  });

  testWidgets('it never times out, and end takes it down for good', (
    tester,
  ) async {
    await pumpHost(tester);
    final notice = TransferNotice(
      messenger,
      text: 'Saving 1 of 3',
      cancel: TransferCancel(),
      cancelLabel: 'Cancel',
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 10));
    notice.text = 'Saving 2 of 3';
    await tester.pumpAndSettle();
    expect(find.text('Saving 2 of 3'), findsOneWidget);

    notice.end();
    messenger.showSnackBar(const SnackBar(content: Text('Saved')));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Saving 2 of 3'), findsNothing);
  });
}
