import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/manage/server_log_screen.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

const _log = '''
2026-10-03T14:05:09Z device #3 online
2026-10-03T14:06:00Z wake: WIN-DESKTOP: asked by jay (computer #3)
2026-10-03T14:06:00Z wake: WIN-DESKTOP: result: sent through Den PC
2026-10-03T14:07:00Z web terminal: closed
''';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('periscope-log'));
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('shows the lines, filters them, and asks for wakes only', (
    tester,
  ) async {
    final asked = <bool>[];
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: SettingsStore(directoryOverride: dir),
        vault: Vault(),
        probe: ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: ServerLogScreen(
            fetch: (wakeOnly) async {
              asked.add(wakeOnly);
              return wakeOnly
                  ? _log.split('\n').where((l) => l.contains('wake')).join('\n')
                  : _log;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(asked, <bool>[false]);
    // The lines laid out in the list (all of them, at this size).
    String shown() => tester
        .widgetList<Text>(
          find.descendant(of: find.byType(ListView), matching: find.byType(Text)),
        )
        .map((t) => t.data)
        .join('\n');
    expect(shown(), contains('device #3 online'));
    expect(find.text('4 lines'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'den pc');
    // Filtered once typing pauses.
    await tester.pump(const Duration(milliseconds: 200));
    expect(shown(), isNot(contains('online')));
    expect(find.text('1 line'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(asked, <bool>[false, true]);
    expect(shown(), isNot(contains('web terminal')));
    expect(find.text('2 lines'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);

    // Copy takes what's shown.
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(copied, contains('result: sent through Den PC'));
    expect(copied, isNot(contains('web terminal')));
    expect(find.text('Copied.'), findsOneWidget);
  });
}
