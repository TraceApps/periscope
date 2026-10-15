import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/widgets/stats_overlay.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  testWidgets('skipped pictures are blamed on the phone, loss on the network', (
    tester,
  ) async {
    late AppLocalizations l;
    await tester.pumpWidget(
      Localizations(
        locale: const Locale('en'),
        delegates: AppLocalizations.localizationsDelegates,
        child: Builder(
          builder: (context) {
            l = AppLocalizations.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump();
    SessionStats stats({int? loss, int? dropped, double? decode}) =>
        SessionStats(
          fps: 30,
          kbps: 4000,
          lossPermille: loss ?? 0,
          dropped: dropped,
          gaps: 0,
          decodeMs: decode,
        );
    expect(stats(dropped: 0).why(l), isNull);
    expect(stats(dropped: 5).why(l), l.statsWhyDecode);
    // Slower to decode than a 60 fps frame lasts, as the browser viewer
    // says, even with nothing skipped yet.
    expect(stats(dropped: 0, decode: 4).why(l), isNull);
    expect(stats(dropped: 0, decode: 20).why(l), l.statsWhyDecode);
    // Packets lost is the first thing said, since it explains skipping.
    expect(stats(loss: 50, dropped: 5).why(l), l.statsWhyLoss);
  });
}
