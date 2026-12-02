// Deleting a snippet says so in the sheet with Undo, which puts it back
// where it was (the web console's SnippetsDialog does the same).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/terminal/snippets.dart';
import 'package:periscope/features/terminal/snippets_sheet.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  test('a snippet put back takes its old place, once', () async {
    final dir = Directory.systemTemp.createTempSync('periscope_snippets_undo_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = SnippetStore(directoryOverride: dir);
    await store.load();
    await store.add('One', 'uptime');
    final two = await store.add('Two', 'df -h\nfree -m');
    await store.add('Three', 'htop');
    await store.remove(two.id);
    expect(store.snippets.map((s) => s.name), <String>['One', 'Three']);
    await store.putBack(two, 1);
    await store.putBack(two, 1);
    expect(store.snippets.map((s) => s.name), <String>['One', 'Two', 'Three']);
    expect(store.snippets[1].command, 'df -h\nfree -m');
    // Kept across a restart, and a place past the end is the end.
    final again = SnippetStore(directoryOverride: dir);
    await again.load();
    expect(again.snippets.map((s) => s.name), <String>['One', 'Two', 'Three']);
    final three = again.snippets.last;
    await again.remove(three.id);
    await again.putBack(three, 9);
    expect(again.snippets.last.name, 'Three');
  });

  testWidgets('Delete says so with Undo, which brings it back', (tester) async {
    final dir = Directory.systemTemp.createTempSync('periscope_snippets_sheet_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = SnippetStore(directoryOverride: dir);
    await tester.runAsync(() async {
      await store.load();
      await store.add('Logs', 'journalctl -f');
      await store.add('Restart', 'sudo systemctl restart nginx');
    });
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: SettingsStore(directoryOverride: dir),
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        snippets: store,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: Builder(
            builder: (context) => TextButton(onPressed: () => showSnippets(context), child: const Text('open')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Logs'), findsNothing);
    expect(find.text('Logs deleted.'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Logs deleted.'), findsNothing);
    expect(store.snippets.map((s) => s.name), <String>['Logs', 'Restart']);
    expect(find.text('Logs'), findsOneWidget);

    // Left alone, the note goes after a while and the delete stands.
    await tester.tap(find.byTooltip('More').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Restart deleted.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Restart deleted.'), findsNothing);
    expect(store.snippets.map((s) => s.name), <String>['Logs']);
  });

  test('the web console\'s dialog does the same', () {
    final dialog = File('rust/crates/periscope-server/web/src/lib/SnippetsDialog.svelte').readAsStringSync();
    expect(dialog, contains("t('snippetsDeleted', { name: deleted.snippet.name })"));
    expect(dialog, contains("onclick={undo}>{t('commonUndo')}"));
    expect(dialog, contains('putBackSnippet(deleted.snippet, deleted.at)'));
    expect(dialog, isNot(contains('run: () => removeSnippet(s.id)')));
  });
}
