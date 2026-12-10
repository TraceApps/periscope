import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/import/import_flow.dart';
import 'package:periscope/features/import/importers.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/port_forward.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

/// From an SSH config to saved hosts: each with its key (brought in from its
/// file, unlocked once, or the saved key it already is), its port forwards
/// and its agent setting.
void main() {
  late Directory dir;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    dir = Directory.systemTemp.createTempSync('periscope-sshimport');
    for (final (name, pass) in <(String, String)>[
      ('plain', ''),
      ('locked', 'secret'),
      ('dup', ''),
    ]) {
      final r = Process.runSync('ssh-keygen', <String>[
        '-q',
        '-t',
        'ed25519',
        '-N',
        pass,
        '-C',
        name,
        '-f',
        '${dir.path}/$name',
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> settle(WidgetTester t) async {
    // Real file and keychain work, and dialogs animating, in turns.
    for (var i = 0; i < 120; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets(
    'hosts arrive with their keys, forwards and agent setting',
    (t) async {
      final hosts = HostStore(directoryOverride: dir);
      final keys = KeyStore(vault: Vault(), directoryOverride: dir);
      await t.runAsync(() async {
        await hosts.load();
        await keys.load();
        await keys.import('mine', File('${dir.path}/dup').readAsStringSync());
      });
      final existing = keys.keys.single;
      final found = sshConfigHosts('''
Host alpha
    HostName 10.0.0.1
    User one
    IdentityFile ${dir.path}/plain
    LocalForward 8080 localhost:80
    DynamicForward 1080
Host beta
    HostName 10.0.0.2
    IdentityFile ${dir.path}/locked
    ForwardAgent yes
    ProxyJump alpha
Host gamma
    HostName 10.0.0.3
    ProxyJump bastion
    IdentityFile ${dir.path}/missing
    IdentityFile ${dir.path}/dup
''');
      // Tall enough that the preview builds all three hosts.
      t.view.physicalSize = const Size(1000, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        AppScope(
          hosts: hosts,
          settings: SettingsStore(directoryOverride: dir),
          vault: Vault(),
          probe: ReachabilityProbe(),
          wake: WakeService(),
          keys: keys,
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
                  onPressed: () => showImportPreview(context, found),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('go'));
      await t.pumpAndSettle();

      // What each brings, in the preview.
      expect(find.text('Import Their Keys Too'), findsOneWidget);
      expect(find.textContaining('Key: plain'), findsOneWidget);
      expect(find.textContaining('2 port forwards'), findsOneWidget);
      expect(find.textContaining('Forwards the SSH agent'), findsOneWidget);
      // A jump host in the file comes across; one that isn't, can't.
      expect(find.textContaining('Connects through alpha'), findsOneWidget);
      expect(
        find.textContaining('Not carried over: ProxyJump bastion'),
        findsOneWidget,
      );

      await t.tap(find.text('Import 3 Hosts'));
      await settle(t);

      // The locked key asks for its passphrase, once.
      expect(find.textContaining('locked has a passphrase'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, 'secret');
      await t.tap(find.text('Unlock'));
      await settle(t);

      Host? named(String label) =>
          hosts.hosts.where((h) => h.label == label).firstOrNull;
      final alpha = named('alpha')!;
      final beta = named('beta')!;
      final gamma = named('gamma')!;
      expect(keys.byId(alpha.sshKeyId)?.label, 'plain');
      expect(alpha.username, 'one');
      expect(alpha.forwards, const <PortForward>[
        PortForward(
          kind: ForwardKind.local,
          listenPort: 8080,
          targetHost: 'localhost',
          targetPort: 80,
        ),
        PortForward(kind: ForwardKind.dynamic, listenPort: 1080),
      ]);
      expect(alpha.forwardAgent, isFalse);
      expect(keys.byId(beta.sshKeyId)?.label, 'locked');
      expect(beta.forwardAgent, isTrue);
      expect(beta.jumpHostId, alpha.id);
      expect(gamma.jumpHostId, isNull);
      // The same key as one already saved: that one, not a copy.
      expect(gamma.sshKeyId, existing.id);
      expect(keys.keys.length, 3);
    },
    // Needs ssh-keygen to make the key files.
    skip: Process.runSync('which', <String>['ssh-keygen']).exitCode != 0,
  );

  test('a ProxyJump goes through the host the file names, saved already '
      'under another label or by another of its names', () {
    const saved = Host(
      id: 's1',
      label: 'Bastion (office)',
      address: '192.0.2.1',
      protocol: Protocol.ssh,
      port: 22,
      username: 'me',
    );
    const found = <ImportedHost>[
      ImportedHost(
        label: 'bastion',
        address: '192.0.2.1',
        protocol: Protocol.ssh,
        port: 22,
        username: 'me',
        otherNames: <String>['jump'],
      ),
    ];
    expect(jumpHostFor('bastion', found, <Host>[saved])?.id, 's1');
    expect(jumpHostFor('jump', found, <Host>[saved])?.id, 's1');
    // Nothing saved for it: nothing to connect through yet.
    expect(jumpHostFor('bastion', found, const <Host>[]), isNull);
    // A saved SSH host by that label, the file having none.
    expect(
      jumpHostFor('Bastion (office)', const <ImportedHost>[], <Host>[saved])?.id,
      's1',
    );
  });
}
