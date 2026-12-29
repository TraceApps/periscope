// The host editor never throws edits away without asking (the web console's
// editor does the same), splits a pasted address into its fields, and
// deletes with the one question the card's menu asks.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/discovery/network_scan.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/data/tags.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/host_delete.dart';
import 'package:periscope/features/hosts/ui/host_editor.dart';
import 'package:periscope/features/hosts/ui/quick_connect.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';
import 'field_finder.dart';

/// A keychain that won't be read ([reads] false) or written: Linux with no
/// Secret Service, or a locked one.
class _BrokenStorage extends Fake implements FlutterSecureStorage {
  _BrokenStorage({this.reads = false});
  final bool reads;
  Never _no() => throw PlatformException(code: 'Libsecret error', message: 'no Secret Service');
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => reads ? null : _no();
  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _no();
  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _no();
}

const _router = Host(
  id: 'r1',
  label: 'Router',
  address: '192.0.2.1',
  protocol: Protocol.ssh,
  port: 22,
  username: 'admin',
);
const _desk = Host(
  id: 'd1',
  label: 'Desk',
  address: '192.0.2.10',
  protocol: Protocol.rdp,
  port: 3389,
  wakeViaId: 'r1',
  macAddress: 'aa:bb:cc:dd:ee:ff',
);
const _nas = Host(
  id: 'n1',
  label: 'NAS',
  address: '192.0.2.11',
  protocol: Protocol.ssh,
  port: 22,
  jumpHostId: 'r1',
);
const _pi = Host(
  id: 'p1',
  label: 'Pi',
  address: '192.0.2.12',
  protocol: Protocol.ssh,
  port: 22,
  jumpHostId: 'r1',
);

void main() {
  late Directory dir;
  late HostStore hosts;
  bool? result;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('periscope-editor-close');
    NetworkScanner.offline = true;
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    result = null;
  });
  tearDown(() {
    NetworkScanner.offline = false;
    dir.deleteSync(recursive: true);
  });

  Future<void> open(
    WidgetTester tester,
    Host host, {
    Size size = const Size(900, 1600),
    Map<String, String> secrets = const <String, String>{},
    Vault? vault,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues(secrets);
    hosts = HostStore(directoryOverride: dir);
    await tester.runAsync(() async {
      await hosts.load();
      await hosts.restore(<Host>[_router, _desk, _nas, _pi], replace: true);
    });
    await tester.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: SettingsStore(directoryOverride: dir),
        vault: vault ?? Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
              onPressed: () async =>
                  result = await showHostEditor(context, existing: host),
                child: const Text('Edit'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Edit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  // Real file and keychain work, a step at a time between frames.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  // As [settle], until the editor has closed: a slow computer takes longer
  // over the save than one settle waits.
  Future<void> closed(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await settle(tester);
      if (result != null) return;
    }
  }

  Finder field(String label) => fieldNamed(label, TextFormField);

  testWidgets('nothing changed: the X, Escape and a click beside it close at '
      'once', (tester) async {
    await open(tester, _nas);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Host'), findsNothing);
    expect(find.text('Discard Changes?'), findsNothing);
    expect(result, isFalse);
  });

  testWidgets('something changed: the X asks, Keep Editing stays with what '
      'was typed, Discard closes', (tester) async {
    await open(tester, _nas);
    await tester.enterText(field('Name'), 'NAS in the attic');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsOneWidget);
    await tester.tap(find.text('Keep Editing'));
    await tester.pumpAndSettle();
    expect(find.text('NAS in the attic'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('NAS in the attic'), findsNothing);
    expect(result, isFalse);
    expect(hosts.hosts.firstWhere((h) => h.id == 'n1').label, 'NAS');
  });

  testWidgets('Cancel asks too when something changed, and closes at once '
      'when nothing did', (tester) async {
    await open(tester, _nas);
    await tester.enterText(field('Name'), 'NAS in the attic');
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsOneWidget);
    await tester.tap(find.text('Keep Editing'));
    await tester.pumpAndSettle();
    expect(find.text('NAS in the attic'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Host'), findsNothing);
    expect(result, isFalse);
    expect(hosts.hosts.firstWhere((h) => h.id == 'n1').label, 'NAS');

    await open(tester, _nas);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsNothing);
    expect(find.text('Edit Host'), findsNothing);
    expect(result, isFalse);
  });

  testWidgets('Escape and a click beside the dialog ask too', (tester) async {
    await open(tester, _nas);
    await tester.enterText(field('Name'), 'Changed');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsOneWidget);
    await tester.tap(find.text('Keep Editing'));
    await tester.pumpAndSettle();
    // Beside the dialog (it's 600 wide in a 900 window).
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsOneWidget);
    await tester.tap(find.text('Keep Editing'));
    await tester.pumpAndSettle();
    expect(find.text('Changed'), findsOneWidget);
  });

  testWidgets('a phone\'s back gesture asks too', (tester) async {
    await open(tester, _nas, size: const Size(400, 800));
    await tester.enterText(field('Name'), 'Changed');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Host'), findsNothing);
  });

  testWidgets('a pasted user@host:port goes into its fields', (tester) async {
    await open(tester, _nas);
    await tester.enterText(field('Address'), 'jay@files.example.com:2222');
    await tester.pump();
    TextFormField f(String label) => tester.widget<TextFormField>(field(label));
    expect(f('Address').controller!.text, 'files.example.com');
    expect(f('Port').controller!.text, '2222');
    expect(f('Username').controller!.text, 'jay');
  });

  testWidgets('tags past the limit stay in the field, said why, not dropped', (
    tester,
  ) async {
    await open(tester, _nas);
    final tagField = fieldNamed('Add a Tag');
    final list = tester.widget(
      find
          .ancestor(
            of: fieldNamed('Address', TextFormField),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.scrollUntilVisible(
      tagField,
      300,
      scrollable: find.byWidget(list),
    );
    await tester.enterText(
      tagField,
      '${[for (var i = 0; i < maxTags; i++) 't${i.toString().padLeft(2, '0')}'].join(', ')}, one-more, and-another',
    );
    // Pasted with commas: each goes in as it's read.
    await tester.pumpAndSettle();
    expect(
      find.byType(InputChip, skipOffstage: false),
      findsNWidgets(maxTags),
    );
    expect(
      tester.widget<TextField>(tagField).controller!.text,
      'one-more, and-another',
    );
    expect(find.text('A host can have up to 20 tags.'), findsOneWidget);
    // Enter on what's left: still refused, still there.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      find.byType(InputChip, skipOffstage: false),
      findsNWidgets(maxTags),
    );
    expect(
      tester.widget<TextField>(tagField).controller!.text,
      'one-more, and-another',
    );
  });

  test('what counts as a pasted address with more than an address in it', () {
    final a = QuickTarget.pasted('jay@desk.lan:2222')!;
    expect((a.target.address, a.target.port, a.target.username, a.named), (
      'desk.lan',
      2222,
      'jay',
      false,
    ));
    final b = QuickTarget.pasted('ssh://desk.lan')!;
    expect((b.target.address, b.target.protocol, b.named), (
      'desk.lan',
      Protocol.ssh,
      true,
    ));
    // A port says where, not what kind: the editor's own choice stays.
    expect(QuickTarget.pasted('192.0.2.5:3389')!.named, isFalse);
    expect(QuickTarget.pasted('[fe80::1]:22')!.target.address, 'fe80::1');
    expect(QuickTarget.pasted('desk:notaport'), isNull);
    // A plain address is left alone, an IPv6 one too.
    expect(QuickTarget.pasted('192.0.2.5'), isNull);
    expect(QuickTarget.pasted('desk.lan'), isNull);
    expect(QuickTarget.pasted('fe80::1'), isNull);
    expect(QuickTarget.pasted('not an address'), isNull);
  });

  testWidgets('Forget Saved Password clears it on Save, and only then', (
    tester,
  ) async {
    await open(
      tester,
      _nas,
      secrets: <String, String>{'host.n1.password': 'hunter2'},
    );
    await settle(tester);
    final vault = Vault();
    final key = (await tester.runAsync(() => vault.password('n1')))!;
    expect(key, 'hunter2');
    await tester.tap(find.text('Forget Saved Password'));
    await tester.pump();
    expect(
      find.text('The saved password is forgotten when you save.'),
      findsOneWidget,
    );
    // Not yet: closing without saving keeps it (after the question).
    expect(await tester.runAsync(() => vault.password('n1')), 'hunter2');
    await tester.tap(find.text('Save'));
    await closed(tester);
    expect(await tester.runAsync(() => vault.password('n1')), isNull);
    expect(result, isTrue);
  });

  testWidgets('no keychain: Save asks first, saves the host without the '
      'password, and never sits on a spinner', (tester) async {
    await open(tester, _nas, vault: Vault(storage: _BrokenStorage()));
    await settle(tester);
    await tester.enterText(field('Password'), 'hunter2');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('Save Without the Password?'), findsOneWidget);
    // Cancel: still editing, Save usable again.
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('Cancel')),
    );
    await settle(tester);
    expect(result, isNull);
    await tester.tap(find.text('Save'));
    await settle(tester);
    await tester.tap(find.text('Save Without Password'));
    await closed(tester);
    expect(result, isTrue);
  });

  testWidgets('a keychain that fails only on the write: the host is saved and '
      'the lost password said', (tester) async {
    await open(tester, _nas, vault: Vault(storage: _BrokenStorage(reads: true)));
    await settle(tester);
    await tester.enterText(field('Password'), 'hunter2');
    await tester.tap(find.text('Save'));
    await closed(tester);
    expect(result, isTrue);
    expect(find.textContaining('Saved NAS without its password'), findsOneWidget);
  });

  test('the hosts that lean on one: those that connect and wake through it',
      () {
    final all = <Host>[_router, _desk, _nas, _pi];
    final leaning = hostDependants(all, _router);
    expect(leaning.connect, <String>['NAS', 'Pi']);
    expect(leaning.wake, <String>['Desk']);
    // A server computer woken through it is named with the hosts.
    const studio = ServerDevice(
      id: 7,
      name: 'Studio',
      owner: 'me',
      group: '',
      fingerprint: '',
      online: false,
      about: <String, Object?>{},
      wakeVia: 'r1',
    );
    expect(
      hostDependants(all, _router, devices: const <ServerDevice>[studio]).wake,
      <String>['Desk', 'Studio'],
    );
    final none = hostDependants(all, _desk);
    expect(none.connect, isEmpty);
    expect(none.wake, isEmpty);
  });

  testWidgets('Delete in the editor asks the card menu\'s question, naming '
      'what connects and wakes through it', (tester) async {
    await open(tester, _router);
    // Named in full, as the web console's editor and the full-screen one.
    await tester.tap(find.text('Delete Host'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Router?'), findsOneWidget);
    expect(
      find.text(
        'Its saved password, preview and port forwards go with it. This '
        "can't be undone.",
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        "NAS and Pi connect through it, and won't until that's changed.",
      ),
      findsOneWidget,
    );
    expect(
      find.text("Desk wakes through it, and won't until that's changed."),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await closed(tester);
    expect(hosts.hosts.any((h) => h.id == 'r1'), isFalse);
    expect(result, isTrue);
  });
}
