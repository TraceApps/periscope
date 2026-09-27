import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/host_card.dart';
import 'package:periscope/features/hosts/ui/status_dot.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  Widget app(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: buildTheme(Brightness.dark),
    home: Scaffold(body: Center(child: child)),
  );

  // Color and shape are the whole signal on screen; a screen reader needs
  // the word.
  testWidgets('a dot on its own is read out as its state', (t) async {
    final semantics = t.ensureSemantics();
    for (final (status, word) in <(Reachability, String)>[
      (Reachability.reachable, 'Online'),
      (Reachability.sleeping, 'Asleep'),
      (Reachability.unreachable, 'Offline'),
      (Reachability.unknown, 'Checking'),
    ]) {
      await t.pumpWidget(app(StatusDot(status: status)));
      expect(find.bySemanticsLabel(word), findsOneWidget, reason: '$status');
    }
    semantics.dispose();
  });

  testWidgets('beside its word, the state is read once, not twice', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    await t.pumpWidget(app(const StatusPill(status: Reachability.reachable)));
    expect(find.bySemanticsLabel('Online'), findsOneWidget);
    semantics.dispose();
  });
}
