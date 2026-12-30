// The Manage Server, People, computer and Settings screens against a fake
// server, for design review (see harness.dart).
// ignore_for_file: invalid_use_of_visible_for_testing_member, unused_element_parameter

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/manage/account_screen.dart';
import 'package:periscope/features/server/manage/admin_screen.dart';
import 'package:periscope/features/server/manage/people_screen.dart';
import 'package:periscope/features/server/manage/computer_bulk.dart';
import 'package:periscope/features/server/manage/computer_screen.dart';
import 'package:periscope/features/server/manage/run_command_sheet.dart';
import 'package:periscope/features/settings/settings_screen.dart';
import 'package:periscope/features/backup/backup_settings.dart';
import 'package:periscope/features/server/server_settings.dart';
import 'package:periscope/features/hosts/ui/host_editor.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/server/help_someone.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

import 'harness.dart';

/// The install link's computer has joined.
bool _joined = false;

/// A server as the real one answers (shapes from its API), recording what
/// was changed.
class _Fake {
  _Fake({this.role = 'admin'});
  final String role;
  final List<(String, String, String)> changes = <(String, String, String)>[];

  static const Map<String, Object?> desk = <String, Object?>{
    'id': 1,
    'name': 'Desk',
    'owner': 'Jay',
    'owner_id': 1,
    'group': 'Home',
    'tags': <String>['office'],
    'access': 'unattended',
    'about': <String, Object?>{
      'id': 'arch',
      'name': 'Arch Linux',
      'version': '0.1.0',
      'kernel': '7.2.7',
      'gpu': 'AMD Radeon',
      'encoder': 'h264 vaapi',
      'files': true,
      'gamepads': false,
      'virtual_display': true,
    },
    'fingerprint': 'AB:CD',
    'mine': true,
    'manage': true,
    'shared_with': 1,
    'temporary': false,
    'agent': 'behind',
    'agent_version': '0.1.0',
    'online': true,
    'viewer': null,
    'last_seen': 1790000000,
    'can_wake': false,
    'commands': 'ok',
  };

  static final Map<String, Object?> laptop = <String, Object?>{
    ...desk,
    'id': 2,
    'name': 'Laptop',
    'tags': <String>[],
    'online': false,
    'agent': 'current',
    'can_wake': true,
  };

  late final MockClient client = MockClient((r) async {
    final json = <String, String>{'content-type': 'application/json'};
    http.Response ok(Object? body) =>
        http.Response(jsonEncode(body), 200, headers: json);
    if (r.method != 'GET') {
      changes.add((
        r.method,
        r.url.path,
        r.body.isEmpty ? '' : jsonEncode(jsonDecode(r.body)),
      ));
    }
    switch ((r.method, r.url.path)) {
      case ('GET', '/api/setup'):
        return ok({'needed': false, 'name': 'Home Lab'});
      case ('GET', '/api/me'):
        return ok({
          'id': 1,
          'name': 'Jay',
          'username': 'jay',
          'role': role,
          'two_step': true,
          'recovery_codes_left': 7,
        });
      case ('GET', '/api/me/sso'):
        return ok({
          'email': 'jay@example.com',
          'has_password': true,
          'links': [
            {'id': 1, 'name': 'Dex', 'email': 'jay@example.com'},
          ],
          'available': <Object>[],
        });
      case ('GET', '/api/me/sessions'):
        return ok({
          'sessions': [
            {'id': 'aaaa', 'current': true, 'client': 'Periscope', 'system': 'Android', 'app': true, 'address': '192.0.2.4', 'created': 1790000000, 'used': 1790000300},
            {'id': 'bbbb', 'current': false, 'client': 'Firefox', 'system': 'Windows', 'app': false, 'address': '203.0.113.7', 'created': 1789990000, 'used': 1789999000},
          ],
        });
      case ('GET', '/api/devices'):
        return ok({
          'devices': [desk, laptop],
        });
      case ('GET', '/api/devices/1'):
        return ok({
          ...desk,
          'machine': {
            'model': 'Desktop PC',
            'cpu': 'Ryzen 9',
            'cores': 16,
            'memory': 34359738368,
            'memory_free': 17179869184,
            'disks': [
              {'path': '/', 'size': 1000000000000, 'free': 400000000000},
            ],
            // Up 19 d 11 h whenever it's drawn (a fixed boot time made
            // the shot change with the clock).
            'boot':
                DateTime.now().millisecondsSinceEpoch ~/ 1000 -
                (19 * 86400 + 11 * 3600 + 600),
            'user': 'jay',
            'battery': {'level': 80, 'charging': true},
            'addresses': [
              {
                'network': 'eno1',
                'address': '192.0.2.5',
                'kind': 'wired',
                'mac': 'aa:bb:cc:dd:ee:ff',
              },
            ],
          },
          'address': '192.0.2.2',
          'notes': 'Under the desk',
          'diagnostics_until': null,
          'shared_names': ['Vic'],
          'recent_commands': [
            {'id': 5, 'by': 'Jay', 'command': 'uname -a', 'run_as': 'agent', 'created': 1790000200, 'state': 'done', 'exit': 0},
            {'id': 4, 'by': 'Jay', 'command': 'systemctl restart nginx', 'run_as': 'agent', 'created': 1790000100, 'state': 'failed', 'exit': 3},
          ],
          'history': [
            {
              'at': 1790000000,
              'who': 'Jay',
              'kind': 'device_changed',
              'detail': {'name': 'Desk'},
            },
            {
              'at': 1790000100,
              'who': null,
              'kind': 'connect',
              'detail': {'from': 'Pixel', 'relay': true},
            },
          ],
        });
      case ('GET', '/api/sessions'):
        return ok({
          'sessions': [
            {
              'device_id': 1,
              'device': 'Desk',
              'owner': 'Jay',
              'viewer': 'Pixel',
              'since': DateTime.now().millisecondsSinceEpoch ~/ 1000 - 125,
              'os': 'arch',
            },
          ],
        });
      case ('POST', '/api/commands'):
        return ok({'id': 5});
      case ('GET', '/api/commands/5'):
        return ok({
          'id': 5,
          'by': 'Jay',
          'command': 'uname -a\ndf -h /',
          'run_as': 'agent',
          'timeout': 60,
          'created': 1790000200,
          'results': [
            {'device': 1, 'name': 'Desk', 'state': 'done', 'exit': 0, 'output': 'Linux desk 7.2.7-arch1-1 #1 SMP PREEMPT_DYNAMIC x86_64 GNU/Linux\nFilesystem      Size  Used Avail Use% Mounted on\n/dev/nvme0n1p2  931G  559G  372G  61% /\n', 'cut': false, 'account': 'root', 'started': 1790000200, 'ended': 1790000201},
            {'device': 2, 'name': 'Laptop', 'state': 'offline', 'exit': null, 'output': '', 'cut': false, 'account': null, 'started': 1790000200, 'ended': 1790000200},
          ],
        });
      case ('POST', '/api/devices/1/disconnect'):
        return ok({'ok': true});
      case ('GET', '/api/devices/1/shares'):
        return ok({
          'people': [2],
          'rights': {'2': 3},
        });
      case ('GET', '/api/hosts'):
        return ok({
          'enabled': true,
          'hosts': <Object>[],
          'folders': [
            {
              'name': 'Lab',
              'shared': false,
              'shared_with': [2],
            },
          ],
        });
      case ('GET', '/api/people/directory'):
        return ok({
          'people': [
            {'id': 1, 'name': 'Jay', 'username': 'jay'},
            {'id': 2, 'name': 'Vic', 'username': 'vic'},
            {'id': 3, 'name': 'Wes', 'username': 'wes'},
          ],
        });
      case ('GET', '/api/people'):
        return ok({
          'people': [
            {
              'id': 1,
              'name': 'Jay',
              'username': 'jay',
              'role': 'admin',
              'created': 1,
              'last_active': 1790000000,
              'computers': 2,
              'you': true,
              'two_step': true,
            },
            {
              'id': 2,
              'name': 'Vic',
              'username': 'vic',
              'role': 'member',
              'created': 1,
              'last_active': null,
              'computers': 0,
              'you': false,
              'two_step': false,
            },
          ],
          'invites': [
            {
              'token': 'abc',
              'url': 'http://srv/invite/abc',
              'role': 'member',
              'expires': 1790600000,
              'by': 'Jay',
            },
          ],
        });
      case ('POST', '/api/join-links'):
        return ok({
          'token': 'h',
          'url': 'https://srv/help/h',
          'command': 'curl -fsSL https://srv/help/h/run.sh | sh',
          'code': '487249705',
          'code_page': 'https://srv/help',
          'qr': _qr(),
          'expires': 1,
        });
      case ('GET', '/api/devices/7/invited'):
        return http.Response(
          jsonEncode({'error': 'That invite has been used or has run out. Ask for a new one.'}),
          410,
          headers: {'content-type': 'application/json'},
        );
      case ('GET', '/api/join-links/h'):
        return ok({
          'joined': _joined ? 'OFFICE-PC' : null,
          'device': _joined ? 1 : null,
          'online': false,
          'opened': true,
        });
      case ('POST', '/api/invites'):
        return ok({
          'token': 'n',
          'url': 'http://srv/invite/n',
          'role': 'member',
          'expires': 1,
          'emailed': true,
        });
      case ('GET', '/api/deploy'):
        return ok({
          'builds': [
            {
              'arch': 'x86_64',
              'label': 'Linux x86_64',
              'file': 'a',
              'sha256': 'x',
              'size': 12000000,
              'modified': 1790000000,
            },
            {
              'arch': 'windows-x64',
              'label': 'Windows x64',
              'file': 'b',
              'sha256': null,
            },
          ],
          'devices': [
            {
              'id': 1,
              'name': 'Desk',
              'arch': 'x86_64',
              'label': 'Linux x86_64',
              'version': '0.1.0',
              'state': 'behind',
              'online': true,
              'in_use': false,
            },
          ],
          'keys': [
            {
              'token': 'k1',
              'name': 'Office rollout',
              'owner': 'Jay',
              'group': 'Office',
              'access': 'unattended',
              'created': 1,
              'expires': null,
              'max_uses': 10,
              'uses': 3,
              'revoked': false,
              'url': 'http://srv/join/k1',
              'command': 'curl -fsSL http://srv/join/k1/install.sh | sh',
            },
          ],
        });
      case ('POST', '/api/devices/bulk'):
        return ok({
          'results': [
            {'id': 2, 'name': 'Laptop', 'ok': true, 'message': 'Wake sent.'},
          ],
          'ok': 1,
          'failed': 0,
        });
      case ('POST', '/api/deploy/update'):
        return ok({'sent': 1});
      case ('GET', '/api/activity'):
        return ok({
          'events': [
            {
              'id': 2,
              'at': 1790000000,
              'actor': 'Jay',
              'kind': 'wake_sent',
              'device_id': 2,
              'device': 'Laptop',
              'detail': {'relayed': 1, 'direct': false},
              'ip': '198.51.100.9',
            },
            {
              'id': 1,
              'at': 1789999000,
              'actor': null,
              'kind': 'sign_in_failed',
              'device_id': null,
              'device': null,
              'detail': {'username': 'root'},
              'ip': '1.2.3.4',
            },
          ],
          'more': false,
        });
      case ('GET', '/api/settings'):
        return ok({
          'name': null,
          'password_policy': 'standard',
          'version': '0.1.0',
          'address': 'http://srv',
          'public_url': null,
          'relay': {
            'port': 28740,
            'address': 'home.example.com',
            'only': false,
          },
          'data': {'folder': '/data', 'size': 1},
          'agents_folder': '/opt/periscope/agents',
          'people': 2,
          'devices': 2,
        });
      case ('GET', '/api/email'):
        return ok({
          'host': 'smtp.example.com',
          'port': 587,
          'secure': false,
          'user': 'me',
          'pass': '••••••••',
          'from': 'Periscope <noreply@example.com>',
          'locked': false,
          'enabled': true,
        });
      case ('GET', '/api/health'):
        return ok({
          'version': '1.0.0',
          'people': 3,
          'computers': 4,
          'online': 3,
          'in_use': 1,
          'address': {'url': 'https://periscope.example.com', 'state': 'ok'},
          'relay': {'on': true, 'last': null, 'state': 'ok'},
          'email': {'on': false, 'state': 'info'},
          'alerts': {'on': false, 'watched': 2, 'state': 'attention'},
          'backups': {
            'schedule': 'off',
            'last': null,
            'overdue': false,
            'error': null,
            'state': 'attention',
          },
          'agents': {'computers': 4, 'behind': 0, 'state': 'ok'},
          'two_step': {
            'passwords': true,
            'without': ['Jay'],
            'state': 'attention',
          },
          'passwords': {'strong': true, 'state': 'ok'},
          'builds': {
            'missing': ['aarch64'],
            'state': 'info',
          },
          'disk': {'free': 42949672960, 'total': 214748364800, 'state': 'ok'},
        });
      case ('GET', '/api/alerts'):
        return ok({
          'webhook_set': true,
          'webhook_hint': '…ab12cd',
          'format': 'ntfy',
          'email': false,
          'email_possible': false,
          'grace_minutes': 5,
          'locked': false,
        });
      case ('GET', '/api/oidc/providers'):
        return ok({
          'providers': [
            {
              'id': 1,
              'name': 'Dex',
              'issuer': 'https://dex.example.com',
              'client_id': 'periscope',
              'secret_set': true,
              'scopes': 'openid profile email',
              'link_by_email': true,
              'auto_register': false,
              'admin_claim': '',
              'admin_value': '',
              'enabled': true,
              'locked': false,
            },
            {
              'id': 2,
              'name': 'Pocket ID',
              'issuer': 'https://pocket-id.example.com',
              'client_id': 'periscope',
              'secret_set': true,
              'scopes': 'openid profile email',
              'link_by_email': false,
              'auto_register': true,
              'admin_claim': 'groups',
              'admin_value': 'periscope-admins',
              'enabled': false,
              'locked': false,
            },
            {
              'id': 3,
              'name': 'Keycloak',
              'issuer': 'https://keycloak.example.com/realms/home',
              'client_id': 'periscope',
              'secret_set': true,
              'scopes': 'openid profile email',
              'link_by_email': true,
              'auto_register': false,
              'admin_claim': '',
              'admin_value': '',
              'enabled': true,
              'locked': true,
            },
          ],
          'redirect_url': 'http://srv/auth/oidc/callback',
          'password_login': true,
          'password_login_locked': false,
        });
    }
    if (r.method != 'GET') return ok({'ok': true});
    return http.Response('{"error":"Not found."}', 404, headers: json);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(loadFonts);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('periscope-manage');
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'server.token': 't0k3n',
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> shoot(
    WidgetTester tester,
    String name,
    Widget screen, {
    Brightness brightness = Brightness.dark,
    Future<void> Function(WidgetTester)? then,
    bool addresses = false,
    bool wide = false,
    String role = 'admin',
  }) async {
    tester.view.physicalSize = wide
        ? const Size(1280, 900)
        : Size(
            1080,
            name == "computer" || name == "account"
                ? 3400
                : (name == "serverset" ? 3600 : 2340),
          );
    tester.view.devicePixelRatio = wide ? 1 : 2.75;
    addTearDown(tester.view.reset);
    final fake = _Fake(role: role);
    final server = await tester.runAsync(() async {
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      await settings.setServerAccount(
        url: 'http://srv',
        username: 'jay',
        name: 'Jay',
      );
      final s = PeriscopeServer(
        settings: settings,
        vault: Vault(),
        client: fake.client,
      );
      await s.load();
      await s.signInWithToken('http://srv', 't0k3n');
      if (addresses) {
        await s.setAddresses(
          home: 'http://192.0.2.10:8080',
          remote: 'periscope.example.com',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return s;
    });
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: server!.settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: server,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(brightness),
          home: screen,
        ),
      ),
    );
    await settle(tester);
    await then?.call(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/manage_${name}_${brightness.name}.png'),
    );
  }

  for (final b in Brightness.values) {
    testWidgets(
      'hub ${b.name}',
      (t) => shoot(t, 'hub', const ServerAdminScreen(), brightness: b),
    );
    testWidgets(
      'overview ${b.name}',
      (t) => shoot(
        t,
        'overview',
        const ServerAdminScreen(),
        brightness: b,
        then: (t) async {
          await t.tap(find.text('Overview'));
          await t.pumpAndSettle();
        },
      ),
    );
    testWidgets(
      'people ${b.name}',
      (t) => shoot(t, 'people', const PeopleScreen(), brightness: b),
    );
    testWidgets(
      'computer ${b.name}',
      (t) => shoot(t, 'computer', const ComputerScreen(1), brightness: b),
    );
    testWidgets(
      'backup ${b.name}',
      (t) => shoot(
        t,
        'backup',
        const Scaffold(body: BackupSettings()),
        brightness: b,
      ),
    );
    testWidgets(
      'serverset ${b.name}',
      (t) => shoot(
        t,
        'serverset',
        const Scaffold(body: ServerSettings()),
        brightness: b,
      ),
    );
    testWidgets(
      'addresses ${b.name}',
      (t) => shoot(
        t,
        'addresses',
        const AccountScreen(),
        brightness: b,
        addresses: true,
        then: (t) async {
          await t.tap(find.text('Server Addresses'));
          await t.pumpAndSettle();
        },
      ),
    );
    testWidgets(
      'agent tip ${b.name}',
      (t) => shoot(
        t,
        'agenttip',
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showHostEditor(
                  context,
                  existing: const Host(
                    id: 'office',
                    label: 'Office PC',
                    address: '192.0.2.10',
                    protocol: Protocol.rdp,
                    port: 3389,
                    username: 'jay',
                  ),
                  agentTip: true,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
        brightness: b,
        then: (t) async {
          await t.tap(find.text('Open'));
          await t.pumpAndSettle();
          expect(find.text('Add Periscope Agent to This Computer'), findsOneWidget);
          expect(find.text('Add Agent'), findsOneWidget);
        },
      ),
    );
    testWidgets(
      'help ${b.name}',
      (t) => shoot(
        t,
        'help',
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () =>
                    showHelpSomeone(context, AppScope.of(context).server!),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
        brightness: b,
        then: (t) async {
          await t.tap(find.text('Open'));
          await t.pumpAndSettle();
          await t.tap(find.text('Get a Code'));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 200)),
          );
          await t.pump(const Duration(seconds: 3));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 200)),
          );
          await t.pump(const Duration(milliseconds: 300));
        },
      ),
    );
    // Add Computer: its choices, the link made, and the computer in; on a
    // phone (never "This Computer") and on a computer.
    for (final wide in <bool>[false, true]) {
      for (final step in <String>['ask', 'member', 'many', 'link', 'joined']) {
        final name = 'add_computer_${step}_${wide ? 'wide' : 'phone'}';
        testWidgets('$name ${b.name}', (t) async {
          debugDefaultTargetPlatformOverride = wide
              ? TargetPlatform.linux
              : TargetPlatform.android;
          await shoot(
            t,
            name,
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () =>
                        showAddComputer(context, AppScope.of(context).server!),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
            brightness: b,
            wide: wide,
            role: step == 'member' ? 'member' : 'admin',
            then: (t) async {
              await t.tap(find.text('Open'));
              await t.pumpAndSettle();
              if (step == 'many') {
                await t.tap(find.text('Many Computers'));
                await t.pumpAndSettle();
              }
              if (step == 'link' || step == 'joined') {
                await t.tap(find.text('Make Link'));
                await t.runAsync(
                  () => Future<void>.delayed(const Duration(milliseconds: 200)),
                );
                await t.pump(const Duration(milliseconds: 300));
              }
              if (step == 'joined') {
                _joined = true;
                await t.pump(const Duration(seconds: 2));
                await t.runAsync(
                  () => Future<void>.delayed(const Duration(milliseconds: 200)),
                );
                await t.pump(const Duration(milliseconds: 300));
                _joined = false;
              }
            },
          );
          debugDefaultTargetPlatformOverride = null;
        });
      }
    }
    // Help Someone's I Have a Helper Invite: the link pasted in, and one
    // that's been used.
    for (final step in <String>['intro', 'paste', 'gone']) {
      final gone = step == 'gone';
      testWidgets(
        'helper invite $step ${b.name}',
        (t) => shoot(
          t,
          switch (step) {
            'intro' => 'helpintro',
            'gone' => 'helperinvitegone',
            _ => 'helperinvite',
          },
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () =>
                      showHelpSomeone(context, AppScope.of(context).server!),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
          brightness: b,
          then: (t) async {
            await t.tap(find.text('Open'));
            await t.pumpAndSettle();
            if (step == 'intro') return;
            await t.tap(find.text(tr.helperInviteHave));
            await t.pumpAndSettle();
            await t.enterText(
              find.byKey(const ValueKey<String>('helper-invite-link')),
              'http://srv/connect/7?invite=0a1b2c3d4e5f60718293a4b5',
            );
            await t.pump();
            if (gone) {
              await t.tap(find.text(tr.helperInviteOpen).last);
              await t.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 200)),
              );
              await t.pumpAndSettle();
              expect(find.text(tr.helperInviteBadTitle), findsOneWidget);
            }
          },
        ),
      );
    }
    // Run Command on two computers: the command typed in, then the
    // results (one done and opened, one offline).
    for (final step in <String>['compose', 'results']) {
      testWidgets(
        'run command $step ${b.name}',
        (t) => shoot(
          t,
          step == 'compose' ? 'runcommand' : 'runresults',
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showRunCommand(
                    context,
                    AppScope.of(context).server!,
                    devices: const <(int, String)>[(1, 'Desk'), (2, 'Laptop')],
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
          brightness: b,
          then: (t) async {
            await t.tap(find.text('Open'));
            await t.pumpAndSettle();
            await t.enterText(
              find.byKey(const ValueKey<String>('run-command-field')),
              'uname -a\ndf -h /',
            );
            await t.pump();
            if (step == 'compose') return;
            await t.tap(find.text(tr.runCommandRun).last);
            await t.pumpAndSettle();
            expect(find.text(tr.runCommandConfirmTitle(2)), findsOneWidget);
            await t.tap(find.text(tr.runCommandRun).last);
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 200)),
            );
            await t.pumpAndSettle();
            await t.tap(find.text('Desk'));
            await t.pumpAndSettle();
            expect(find.textContaining('Linux desk'), findsOneWidget);
            expect(find.text(tr.runStateOffline), findsOneWidget);
          },
        ),
      );
    }
    testWidgets(
      'sign-in ${b.name}',
      (t) => shoot(
        t,
        'signin',
        const ServerAdminScreen(),
        brightness: b,
        then: (t) async {
          await t.tap(find.text('Sign-In'));
          await t.pumpAndSettle();
        },
      ),
    );
    testWidgets(
      'provider dialog ${b.name}',
      (t) => shoot(
        t,
        'ssodialog',
        const ServerAdminScreen(),
        brightness: b,
        then: (t) async {
          await t.tap(find.text('Sign-In'));
          await t.pumpAndSettle();
          await t.tap(find.text('Add Provider'));
          await t.pumpAndSettle();
        },
      ),
    );
    testWidgets(
      'provider dialog more ${b.name}',
      (t) => shoot(
        t,
        'ssodialogmore',
        const ServerAdminScreen(),
        brightness: b,
        then: (t) async {
          await t.tap(find.text('Sign-In'));
          await t.pumpAndSettle();
          await t.tap(find.text('Add Provider'));
          await t.pumpAndSettle();
          await t.ensureVisible(find.text('More'));
          await t.tap(find.text('More'));
          await t.pumpAndSettle();
          await t.ensureVisible(
            find.text('Off hides its button, and keeps everything else.'),
          );
          await t.pumpAndSettle();
        },
      ),
    );
    testWidgets(
      'account ${b.name}',
      (t) => shoot(
        t,
        'account',
        const AccountScreen(),
        brightness: b,
        then: (t) async {
          await t.ensureVisible(find.text('End All Others'));
          await t.pumpAndSettle();
        },
      ),
    );
    testWidgets(
      'settings ${b.name}',
      (t) => shoot(t, 'settings', const SettingsScreen(), brightness: b),
    );
  }
}

/// A stand-in for the server's QR code (same size and look): three corner
/// squares and a fixed scatter of modules.
String _qr() {
  final cells = StringBuffer();
  void box(int x, int y, int w) =>
      cells.write('<rect x="$x" y="$y" width="$w" height="$w"/>');
  for (final (x, y) in <(int, int)>[(4, 4), (18, 4), (4, 18)]) {
    cells
      ..write('<rect x="$x" y="$y" width="7" height="7"/>')
      ..write('<rect x="${x + 1}" y="${y + 1}" width="5" height="5" fill="#fff"/>');
    box(x + 2, y + 2, 3);
  }
  var seed = 7;
  for (var y = 4; y < 25; y++) {
    for (var x = 4; x < 25; x++) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      final corner = (x < 12 && y < 12) || (x > 16 && y < 12) || (x < 12 && y > 16);
      if (!corner && seed % 2 == 0) box(x, y, 1);
    }
  }
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 29 29">'
      '<rect width="29" height="29" fill="#fff"/>$cells</svg>';
}
