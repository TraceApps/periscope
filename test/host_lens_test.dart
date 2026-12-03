import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/core/widgets/launch_reveal.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/host_card.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

/// A 1x1 PNG, standing in for a desktop's last picture.
final Uint8List _picture = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('periscope-lens'));
  tearDown(() => dir.deleteSync(recursive: true));

  Host host({String? mac}) => Host(
    id: 'h1',
    label: 'Office Workstation',
    address: '192.0.2.15',
    protocol: Protocol.rdp,
    port: 3389,
    macAddress: mac,
  );

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    bool reduceMotion = false,
    double textScale = 1,
    double width = 320,
    bool note = false,
  }) async {
    final settings = SettingsStore(directoryOverride: dir);
    await tester.runAsync(settings.load);
    final vault = Vault();
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: settings,
        vault: vault,
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: vault, directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: PeriscopeServer(settings: settings, vault: vault),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduceMotion),
            child: app!,
          ),
          home: Scaffold(
            body: Center(
              // A card is as tall as its words need (its row takes the
              // tallest's height); in a column with room to spare here.
              child: SizedBox(
                width: width,
                child: SingleChildScrollView(child: child),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  HostCard card(Host h, Reachability status) => HostCard(
    host: h,
    status: status,
    preview: _picture,
    onConnect: () {},
    onAction: (_) {},
  );

  testWidgets('online: the picture as it is, status and address under it', (
    tester,
  ) async {
    await pump(tester, card(host(), Reachability.reachable));
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(ColorFiltered), findsNothing);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('192.0.2.15'), findsOneWidget);
    // No status pill over the picture, no words fighting it.
    expect(find.byType(StatusPill), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('asleep: the picture dimmed, and Wake where the address was', (
    tester,
  ) async {
    final acted = <HostAction>[];
    await pump(
      tester,
      HostCard(
        host: host(mac: '02:00:00:00:00:01'),
        status: Reachability.sleeping,
        preview: _picture,
        onConnect: () {},
        onAction: acted.add,
      ),
    );
    expect(find.byType(ColorFiltered), findsOneWidget);
    expect(find.text('Asleep'), findsOneWidget);
    expect(find.text('192.0.2.15'), findsNothing);
    await tester.tap(find.text('Wake'));
    expect(acted, <HostAction>[HostAction.wake]);
  });

  testWidgets('Wake on an asleep card is a finger\'s worth on a touch screen', (
    tester,
  ) async {
    final acted = <HostAction>[];
    await pump(
      tester,
      HostCard(
        // Tags under the line, which a finger just below Wake lands on.
        host: host(mac: '02:00:00:00:00:01').copyWith(tags: const <String>['office', 'windows']),
        status: Reachability.sleeping,
        preview: _picture,
        onConnect: () {},
        onAction: acted.add,
      ),
    );
    final word = tester.getRect(
      find.ancestor(of: find.text('Wake'), matching: find.byType(InkWell)).first,
    );
    expect(word.width, greaterThanOrEqualTo(Tk.minTap));
    // A finger a little above and a little below the word still wakes it
    // (44 tall in all), though the line is shorter.
    final reach = (Tk.minTap - word.height) / 2;
    await tester.tapAt(Offset(word.center.dx, word.top - reach + 1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(acted, <HostAction>[HostAction.wake], reason: 'above');
    await tester.tapAt(Offset(word.center.dx, word.bottom + reach - 1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(acted, <HostAction>[HostAction.wake, HostAction.wake], reason: 'below');
  });

  testWidgets('a card is the same height asleep or not (no jump on waking)', (
    tester,
  ) async {
    await pump(
      tester,
      HostCard(
        host: host(mac: '02:00:00:00:00:01'),
        status: Reachability.sleeping,
        preview: _picture,
        onConnect: () {},
        onAction: (_) {},
      ),
    );
    final asleep = tester.getSize(find.byType(HostCard)).height;
    await pump(tester, card(host(mac: '02:00:00:00:00:01'), Reachability.reachable));
    expect(tester.getSize(find.byType(HostCard)).height, asleep);
  });

  testWidgets('the status line grows with larger text, not cut off', (
    tester,
  ) async {
    await pump(tester, card(host(), Reachability.reachable), textScale: 2);
    // 13 px at twice the size: more than the line's old fixed 20.
    expect(tester.getSize(find.text('Online')).height, greaterThan(20));
    final line = find
        .ancestor(of: find.text('Online'), matching: find.byType(LayoutBuilder))
        .first;
    expect(
      tester.getSize(line).height,
      greaterThanOrEqualTo(tester.getSize(find.text('Online')).height),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('asleep with no way to wake it: the address stays', (
    tester,
  ) async {
    await pump(tester, card(host(), Reachability.sleeping));
    expect(find.text('Wake'), findsNothing);
    expect(find.text('192.0.2.15'), findsOneWidget);
  });

  testWidgets('off: no picture, its mark on a quiet surface', (tester) async {
    await pump(tester, card(host(), Reachability.unreachable));
    expect(find.byType(Image), findsNothing);
    expect(find.text('Offline'), findsOneWidget);
  });

  testWidgets('previews off: the mark, never the picture', (tester) async {
    await pump(
      tester,
      HostCard(
        host: host(),
        status: Reachability.reachable,
        preview: _picture,
        showPreview: false,
        onConnect: () {},
        onAction: (_) {},
      ),
    );
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });

  /// The lens's ring of light, if it's lit.
  List<BoxShadow> ring(WidgetTester tester) {
    final lens = tester.widget<AnimatedContainer>(
      find
          .descendant(
            of: find.byType(AspectRatio),
            matching: find.byType(AnimatedContainer),
          )
          .first,
    );
    return (lens.decoration! as BoxDecoration).boxShadow ?? const <BoxShadow>[];
  }

  testWidgets('woken: the lens pings once, then rests', (tester) async {
    await pump(tester, card(host(), Reachability.sleeping));
    expect(ring(tester), isEmpty);
    await pump(tester, card(host(), Reachability.reachable));
    await tester.pump(const Duration(milliseconds: 200));
    expect(ring(tester), isNotEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(ring(tester), isEmpty);
    // Still on: no more pings at the next check.
    await pump(tester, card(host(), Reachability.reachable));
    await tester.pump(const Duration(milliseconds: 200));
    expect(ring(tester), isEmpty);
  });

  testWidgets('reduced motion: no ping', (tester) async {
    await pump(tester, card(host(), Reachability.sleeping), reduceMotion: true);
    await pump(
      tester,
      card(host(), Reachability.reachable),
      reduceMotion: true,
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(ring(tester), isEmpty);
  });

  testWidgets('a session grows out of the lens, not the whole card', (
    tester,
  ) async {
    await pump(tester, card(host(), Reachability.reachable));
    // The name too: the card connects, and the lens is still the origin.
    await tester.tap(find.text('Office Workstation'));
    final origin = LaunchOrigin.take()!;
    expect(origin.width, closeTo(320, 0.5));
    expect(origin.height, closeTo(200, 0.5));
  });

  for (final scale in <double>[1, 1.15, 1.3, 1.5, 2]) {
    testWidgets('at ${scale}x text, a narrow card with a note and tags fits', (
      tester,
    ) async {
      await pump(
        tester,
        HostCard(
          host: Host(
            id: 'h2',
            label: 'Office Workstation With a Long Name',
            address: '192.0.2.15',
            protocol: Protocol.rdp,
            port: 3389,
            notes: 'BIOS is F2, under the desk',
            tags: const <String>['office', 'windows', 'gpu'],
          ),
          status: Reachability.reachable,
          onConnect: () {},
          onAction: (_) {},
        ),
        width: 240,
        note: true,
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
      // Every tag, onto more lines where they don't fit on one (the web's
      // card), none cut off.
      for (final tag in <String>['office', 'windows', 'gpu']) {
        expect(find.text(tag), findsOneWidget);
      }
    });
  }
}
