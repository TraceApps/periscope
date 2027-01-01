import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/core/widgets/page_parts.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/widgets/settings_widgets.dart' show SettingsGroup, SettingsRow, SettingsSwitch;
import 'package:periscope/core/widgets/page_parts.dart' show BackLink;
import 'package:periscope/core/widgets/ps_select.dart';
import 'package:periscope/features/backup/backup_settings.dart'
    show WebHostsOffer;
import 'package:periscope/features/files/files_home.dart';
import 'package:periscope/features/settings/settings_screen.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/host_actions.dart';
import 'package:periscope/features/hosts/ui/host_card.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/power/power_sheet.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/manage/backups_screen.dart';
import 'package:periscope/features/server/manage/account_screen.dart';
import 'package:periscope/features/server/sso_flow.dart';
import 'package:periscope/features/server/manage/admin_screen.dart';
import 'package:periscope/features/server/manage/computer_bulk.dart';
import 'package:periscope/features/server/manage/computer_screen.dart';
import 'package:periscope/features/hosts/ui/hosts_screen.dart';
import 'package:periscope/features/server/manage/people_screen.dart';
import 'package:periscope/features/server/manage/deploy_screen.dart';
import 'package:periscope/features/server/manage/manage_common.dart';
import 'package:periscope/features/server/manage/activity_screen.dart';
import 'package:periscope/features/sessions/sessions_overview.dart';
import 'package:periscope/features/server/manage/share_folder.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:periscope/core/widgets/spinner.dart';
import 'field_finder.dart';

/// A server as the real one answers (shapes from its API), recording what
/// was changed.
class _Fake {
  _Fake({
    this.role = 'admin',
    this.missing = const <String>{},
    Set<String>? failing,
  }) : failing = failing ?? <String>{};
  final String role;

  /// Paths an older server doesn't have: answered 404.
  final Set<String> missing;

  /// Paths that fail on the server this time: answered 500.
  final Set<String> failing;

  /// The server no longer knows this device's session.
  bool unauthorized = false;

  /// Record Sessions, as GET /api/settings says it.
  bool recordSessions = false;

  /// A provider the person could add (Account > Sign-In Methods).
  bool ssoToAdd = false;

  /// An account a provider made: no password, and whether its sign-in is
  /// fresh enough to set one.
  bool noPassword = false;
  bool fresh = false;

  /// Password sign-in turned off at the server.
  bool passwordsOff = false;

  /// Signed in on many devices (more than Signed-In Devices shows at once).
  bool manySessions = false;
  final List<(String, String, String)> changes = <(String, String, String)>[];

  /// Every request, to see what was asked for.
  final List<http.BaseRequest> requests = <http.BaseRequest>[];

  /// Paths the server refuses this time, each with its sentence (409).
  final Map<String, String> refusing = <String, String>{};

  /// Paths whose changes the server refuses (reading them still works).
  final Map<String, String> refusingWrites = <String, String>{};

  /// The computers the server lists, when not Desk and Laptop.
  List<Map<String, Object?>>? devices;

  /// The computer list isn't answered until this completes.
  Completer<void>? holdDevices;

  /// Desk's detailed logging is kept on (turned on from its page).
  bool diagnosticsKeep = false;

  /// Laptop's page, as someone it's shared with sees it (not theirs to
  /// manage) when false.
  bool laptopManage = true;

  /// Laptop's owner's name on its page, when not Jay's.
  String? laptopOwner;

  /// Desk's agent against the server's build on Deploy.
  String deskBuild = 'behind';

  /// What the server answers a Power request with.
  Map<String, Object?> powerAnswer = <String, Object?>{'ok': true};

  /// The restart the server is watching once one is asked (restart.rs):
  /// still going down, as it would be the moment after.
  Map<String, Object?>? restart;

  /// A Power request isn't answered until this completes.
  Completer<void>? holdPower;

  /// Laid over Server > Alerts (GET /api/alerts).
  Map<String, Object?> alerts = <String, Object?>{};

  /// What the install link says of its computer once it's in.
  Map<String, Object?> joinLink = <String, Object?>{};

  /// Until when Desk logs in detail, for an hour of it.
  int? diagnosticsUntil;

  /// Desk's history, in place of its usual one.
  List<Object?>? history;

  /// Every deploy key turned off.
  bool keysOff = false;

  /// Laid over Desk's page (GET /api/devices/1).
  Map<String, Object?> deskPage = <String, Object?>{};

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
      'lock_on_disconnect': false,
    },
    'fingerprint': 'AB:CD',
    'mine': true,
    'manage': true,
    'shared_with': 1,
    'temporary': false,
    'agent': 'behind',
    'agent_version': '0.1.0',
    'runs_as': 'person',
    'online': true,
    'viewer': null,
    'last_seen': 1790000000,
    'can_wake': false,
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
    requests.add(r);
    final json = <String, String>{'content-type': 'application/json'};
    // As an older server answers a page it doesn't have: its own plain
    // "Not found", not an answer about one thing.
    if (missing.contains(r.url.path)) {
      return http.Response('Not found', 404);
    }
    if (failing.contains(r.url.path)) {
      return http.Response(
        jsonEncode({'error': 'database is locked'}),
        500,
        headers: json,
      );
    }
    http.Response ok(Object? body) =>
        http.Response(jsonEncode(body), 200, headers: json);
    if (r.url.path.endsWith('/power')) {
      if (holdPower case final hold?) await hold.future;
    }
    if (r.method != 'GET' && refusingWrites[r.url.path] != null) {
      return http.Response(
        jsonEncode({'error': refusingWrites[r.url.path]}),
        409,
        headers: json,
      );
    }
    if (refusing[r.url.path] case final why?) {
      return http.Response(jsonEncode({'error': why}), 409, headers: json);
    }
    if (r.method != 'GET') {
      changes.add((
        r.method,
        r.url.path,
        // A file sent whole (a backup to restore) is noted by its size.
        r.body.isEmpty
            ? ''
            : r.headers['content-type'] == 'application/octet-stream'
            ? '${r.bodyBytes.length} bytes'
            : jsonEncode(jsonDecode(r.body)),
      ));
    }
    if (unauthorized && r.url.path != '/api/setup') {
      return http.Response(
        jsonEncode({'error': 'Sign in first.'}),
        401,
        headers: json,
      );
    }
    switch ((r.method, r.url.path)) {
      // Recordings (none kept yet), and what they can be filtered by.
      case ('GET', '/api/recordings'):
        return ok({
          'recordings': <Object?>[],
          'more': false,
          'computers': [
            {'id': 1, 'name': 'Desk'},
          ],
          'people': <String>[],
          'keep_days': 30,
          'most_gb': 100,
          'used': 0,
          'on': true,
          'may_delete': true,
        });
      // An install link (Add This Computer), not used yet.
      case ('POST', '/api/join-links'):
        return ok({
          'token': 'J1',
          'url': 'http://srv/join/J1',
          'expires': 4102444800,
        });
      case ('GET', '/api/join-links/J1'):
        return ok({
          'joined': null,
          'device': null,
          'usable': true,
          ...joinLink,
        });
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
          'has_password': !noPassword,
          'fresh': fresh,
          'password_login': !passwordsOff,
          'links': [
            {'id': 1, 'name': 'Dex', 'email': 'jay@example.com'},
          ],
          'available': <Object>[
            if (ssoToAdd) {'id': 2, 'name': 'Example ID'},
          ],
        });
      case ('POST', '/api/devices/1/lock-on-disconnect'):
        return ok({'ok': true});
      case ('POST', '/api/me/password/first'):
        noPassword = false;
        return ok({'ok': true, 'signed_out': 0});
      case ('POST', '/api/me/two-step/off'):
        return ok({'ok': true});
      case ('POST', '/api/me/sso/link-ticket'):
        return ok({'ticket': 'tk'});
      case ('GET', '/api/me/sso/confirm/held'):
        return ok({
          'provider': 'Example ID',
          'account': 'alice@example.com',
          'name': 'Jay',
          'username': 'jay',
        });
      case ('POST', '/api/me/sso/confirm/held'):
      case ('DELETE', '/api/me/sso/confirm/held'):
        return ok({'ok': true});
      case ('GET', '/api/me/sessions'):
        return ok({
          'sessions': [
            {
              'id': 'aaaa',
              'current': true,
              'client': 'Periscope',
              'system': 'Linux',
              'app': true,
              'address': '192.0.2.4',
              'created': 1700000000,
              'used': 1700000000,
            },
            {
              'id': 'bbbb',
              'current': false,
              'client': 'Firefox',
              'system': 'Windows',
              'app': false,
              'address': '203.0.113.7',
              'created': 1700000000,
              'used': 1700000000,
            },
            // From before the server kept any of it.
            {'id': 'cccc', 'current': false, 'app': false},
            if (manySessions)
              for (var i = 1; i <= 6; i++)
                {
                  'id': 'old$i',
                  'current': false,
                  'client': 'Chrome',
                  'system': 'macOS',
                  'app': false,
                  'used': 1600000000 - i,
                },
          ],
        });
      case ('DELETE', '/api/me/sessions/bbbb'):
        return ok({'ok': true});
      case ('DELETE', '/api/me/sessions'):
        return ok({'ended': 2});
      case ('GET', '/api/devices'):
        if (holdDevices case final hold?) await hold.future;
        return ok({'devices': devices ?? <Object?>[desk, laptop]});
      case ('GET', '/api/devices/1'):
        return ok({
          ...desk,
          'restart': ?restart,
          'machine': {
            'model': 'Desktop PC',
            'cpu': 'Ryzen 9',
            'cores': 16,
            'memory': 34359738368,
            'memory_free': 17179869184,
            'disks': [
              {'path': '/', 'size': 1000000000000, 'free': 400000000000},
            ],
            'boot': 1789990000,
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
          'latency': [
            [1790000000, 24],
            [1790000015, null],
            [1790000030, 31],
          ],
          'notes': 'Under the desk',
          ...deskPage,
          'diagnostics_until':
              diagnosticsUntil ?? (diagnosticsKeep ? 32503680000 : null),
          'diagnostics_keep': diagnosticsKeep,
          'shared_names': ['Vic'],
          'history': history ?? [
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
      case ('POST', '/api/devices/1/power'):
        if ((jsonDecode(r.body) as Map)['action'] case 'restart' ||
            'restart_safe' when powerAnswer['answered'] != false) {
          restart = <String, Object?>{'phase': 'shutting_down', 'elapsed': 0};
        }
        return ok(powerAnswer);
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
      case ('POST', '/api/devices/1/disconnect'):
        return ok({'ok': true});
      case ('POST', '/api/devices/1/diagnostics'):
        final b = jsonDecode(r.body) as Map<String, Object?>;
        diagnosticsKeep = b['on'] == true && b['keep'] == true;
        return ok({
          'ok': true,
          'until': diagnosticsKeep ? 32503680000 : null,
          'keep': diagnosticsKeep,
        });
      case ('GET', '/api/devices/1/logs')
          when r.url.queryParameters['list'] == 'true':
        return ok(<String, Object?>{
          'logs': <Object?>[
            <String, Object?>{
              'id': '2026-10-03-140600-session',
              'kind': 'session',
              'started': 1791036360,
              'ended': 1791036420,
              'viewers': <String>['Pixel'],
              'bytes': 2048,
            },
            <String, Object?>{
              'id': '2026-10-03-140000-agent',
              'kind': 'agent',
              'started': 1791036000,
              'ended': null,
              'viewers': <String>[],
              'bytes': 1024,
            },
          ],
        });
      case ('GET', '/api/devices/1/logs'):
        expect(r.url.queryParameters['log'], '2026-10-03-140600-session');
        return http.Response(
          '2026-10-03T14:05:09 agent: connected to http://srv\n'
          '2026-10-03T14:06:00 agent: Pixel connecting through the server\n'
          '2026-10-03T14:07:00 agent: detailed logging on until turned off\n',
          200,
          headers: <String, String>{
            'content-type': 'text/plain; charset=utf-8',
          },
        );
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
      case ('GET', '/api/people/2/removal'):
        return ok({
          'computers': 0,
          'deploy_keys': 2,
          'invites': 1,
          'reset_links': 1,
          'share_links': 0,
        });
      case ('DELETE', '/api/people/2'):
        return ok({'moved': 0, 'deploy_keys': 2, 'invites': 1, 'share_links': 0});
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
      case ('GET', '/api/auth/providers'):
        return ok({'can_reset': canEmail, 'providers': []});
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
              'state': deskBuild,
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
              'revoked': keysOff,
              'url': 'http://srv/join/k1',
              'command': 'curl -fsSL http://srv/join/k1/install.sh | sh',
            },
            {
              'token': 'k0',
              'name': 'Old rollout',
              'owner': 'Jay',
              'group': 'Office',
              'access': 'unattended',
              'created': 1,
              'expires': null,
              'max_uses': null,
              'uses': 1,
              'revoked': true,
              'url': 'http://srv/join/k0',
              'command': 'curl -fsSL http://srv/join/k0/install.sh | sh',
            },
          ],
        });
      case ('POST', '/api/devices/bulk'):
        // Each computer asked for, answered as done.
        final ids = ((jsonDecode(r.body) as Map)['ids'] as List).cast<int>();
        final all = devices ?? <Map<String, Object?>>[desk, laptop];
        return ok({
          'results': [
            for (final id in ids)
              {
                'id': id,
                'name': all.firstWhere((d) => d['id'] == id)['name'],
                'ok': true,
                'message': 'Wake sent.',
              },
          ],
          'ok': ids.length,
          'failed': 0,
        });
      case ('POST', '/api/deploy/update'):
        return ok({'sent': 1});
      case ('GET', '/api/backups'):
        return ok({
          'schedule': 'daily',
          'time': '03:00',
          'retention': 7,
          'locked': false,
          'folder': '/data/backups',
          'next': 1790100000,
          'zone': 'Europe/Berlin',
          'offset': 7200,
          'pull': null,
          'last_error': null,
          'running': false,
          'backups': [
            {
              'name': 'periscope-20261002-030000.db.gz',
              'at': 1790000000,
              'size': 4096,
            },
          ],
        });
      case ('PUT', '/api/backups/schedule'):
      case ('POST', '/api/backups'):
        return ok({'ok': true});
      case ('POST', '/api/backups/periscope-20261002-030000.db.gz/download'):
        return http.Response.bytes(<int>[1, 2, 3], 200);
      case ('PUT', '/api/backups/upload-restore'):
        // Never a pooled connection (a refusal before the file is read
        // closes it, and reused it breaks the next ask).
        if (r.persistentConnection) return http.Response('{"error":"pooled"}', 400);
        // Locked with "right": asked for, and asked again when it's wrong.
        final sent = r.headers['x-backup-passphrase'];
        if (sent == null) return http.Response('{"error":"That backup is locked with a passphrase."}', 428);
        if (utf8.decode(base64Decode(sent)) != 'right') {
          return http.Response('{"error":"That passphrase doesn\'t open this backup."}', 428);
        }
        return ok({'ok': true, 'restarting': true});
      case ('POST', '/api/backups/token'):
        return ok({'token': 'pbk_0123abcd', 'pull': {'since': 1790000000, 'last': null}});
      case ('POST', '/api/backups/periscope-20261002-030000.db.gz/restore'):
        return ok({'ok': true, 'restarting': true});
      case ('GET', '/api/activity'):
        return ok({
          'events': [
            {
              'id': 4,
              'at': 1790000200,
              'actor': null,
              'kind': 'upgrade_failed',
              'device_id': 1,
              'device': 'Desk',
              'detail': {'why': 'nobody approved it at the computer'},
              'ip': '',
            },
            {
              'id': 3,
              'at': 1790000100,
              'actor': 'Jay',
              'kind': 'diagnostics_on',
              'device_id': 1,
              'device': 'Desk',
              'detail': {'keep': true},
              'ip': '198.51.100.9',
            },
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
              'ip': '203.0.113.4',
            },
            // The same again a minute before: folded into one row.
            {
              'id': 0,
              'at': 1789998940,
              'actor': null,
              'kind': 'sign_in_failed',
              'device_id': null,
              'device': null,
              'detail': {'username': 'root'},
              'ip': '203.0.113.4',
            },
          ],
          'more': false,
        });
      case ('GET', '/api/settings'):
        return ok({
          'name': null,
          'password_policy': 'standard',
          'web_terminal': false,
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
          'record_sessions': recordSessions,
          'recordings': {'keep_days': 30, 'most_gb': 100, 'used': 1572864, 'folder': '/data/recordings'},
        });
      case ('GET', '/api/devices/2'):
        return ok({
          ...laptop,
          'manage': laptopManage,
          'owner': ?laptopOwner,
          'machine': {
            'addresses': [
              {
                'network': 'eno1',
                'address': '192.0.2.6',
                'kind': 'wired',
                'mac': 'aa:bb:cc:dd:ee:01',
              },
            ],
          },
          'address': '192.0.2.2',
          'notes': '',
          'shared_names': <String>[],
          'history': <Object?>[],
        });
      case ('POST', '/api/devices/2/probe'):
        return ok({
          'via': 'Desk',
          'through': 'computer',
          'address': '192.0.2.6',
          'replies': [1.2, 1.0, null, 1.1],
        });
      case ('POST', '/api/devices/1/ping'):
        return ok({
          'replies': [21, 24, null, 30, 22, 23, 25, 24, 26, 22],
        });
      case ('GET', '/api/health'):
        return ok({
          'version': '0.1.0',
          'people': 2,
          'computers': 2,
          'online': 1,
          'in_use': 0,
          'address': {'url': null, 'state': 'info'},
          'relay': {'on': true, 'last': null, 'state': 'ok'},
          'email': {'on': true, 'state': 'ok'},
          'alerts': {'on': false, 'watched': 1, 'state': 'attention'},
          'backups': {
            'schedule': 'daily',
            'last': null,
            'overdue': false,
            'error': null,
            'state': 'ok',
          },
          'agents': {'computers': 2, 'behind': 1, 'state': 'attention'},
          'two_step': {'passwords': true, 'without': <String>[], 'state': 'ok'},
          'passwords': {'strong': false, 'state': 'info'},
          'builds': {'missing': <String>[], 'state': 'ok'},
          'disk': {'free': 42949672960, 'total': 214748364800, 'state': 'ok'},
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
      case ('GET', '/api/alerts'):
        return ok({
          'webhook_set': true,
          'webhook_hint': '…ab12cd',
          'format': 'ntfy',
          'email': false,
          'email_possible': false,
          'grace_minutes': 5,
          'locked': false,
          ...alerts,
        });
      case ('POST', '/api/alerts/test'):
        return ok({
          'results': {'webhook': 'ok'},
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

/// Whether the fake server can send email (GET /api/auth/providers).
bool canEmail = true;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('periscope-manage');
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'server.token': 't0k3n',
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// Lets the screen's requests be answered, then draws what they brought.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();
  }

  Future<_Fake> open(
    WidgetTester tester,
    Widget screen, {
    String role = 'admin',
    Set<String> missing = const <String>{},
    Set<String>? failing,
    void Function(_Fake fake)? before,
    bool phone = false,
    Brightness brightness = Brightness.dark,
    Size? size,
    bool settles = true,
  }) async {
    tester.view.physicalSize = size ?? Size(phone ? 390 : 900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = _Fake(
      role: role,
      missing: missing,
      failing: failing,
    );
    before?.call(fake);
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
      // Held back (a test of the loading page): signed in, list not in.
      final signing = s.signInWithToken('http://srv', 't0k3n');
      if (fake.holdDevices == null) {
        await signing;
      } else {
        unawaited(signing);
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return s;
    });
    final settings = server!.settings;
    final hosts = HostStore(directoryOverride: dir);
    await tester.runAsync(hosts.load);
    await tester.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: server,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(brightness),
          home: screen,
        ),
      ),
    );
    // A held list keeps its spinner turning: nothing to settle (nor a page
    // that waits with a pulse).
    if (fake.holdDevices == null && settles) {
      await settle(tester);
    } else {
      await tester.pump();
    }
    return fake;
  }

  testWidgets('Server leads to its backups', (tester) async {
    await open(tester, const ServerAdminScreen());
    expect(find.text('Server Backups'), findsOneWidget);
  });

  testWidgets('Computers: the server\'s computers in their groups, found by '
      'tag, picked and woken together', (tester) async {
    final fake = await open(tester, const HostsScreen());
    await tester.runAsync(
      () =>
          AppScope.of(tester.element(find.byType(HostsScreen))).server!
              .refresh(),
    );
    await settle(tester);
    expect(find.text('Desk'), findsOneWidget);
    expect(find.text('Laptop'), findsOneWidget);
    // Their group heading, as the web's: no section of the server's own.
    expect(find.text('Home'), findsWidgets);
    expect(find.text('2 computers, 1 online, 1 asleep'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'tag:office');
    await tester.pump();
    expect(find.text('Laptop'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'status:asleep');
    await tester.pump();
    expect(find.text('Desk'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();

    // Picked from its sheet, then woken from the bar.
    await tester.longPress(find.text('Laptop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Wake'));
    await settle(tester);
    expect(fake.changes.last, (
      'POST',
      '/api/devices/bulk',
      '{"ids":[2],"action":"wake"}',
    ));
  });

  testWidgets('Computers: a spinner while the server\'s list loads, never '
      '"No computers yet"', (tester) async {
    final fake = await open(
      tester,
      const HostsScreen(),
      before: (f) => f.holdDevices = Completer<void>(),
    );
    expect(find.text('Nothing Here Yet'), findsNothing);
    expect(find.byType(PsSpinner), findsOneWidget);
    // The list arrives: its computers, and no spinner.
    fake.holdDevices!.complete();
    // The answer comes over a real socket: wait for it, however slow the
    // machine, instead of a fixed pause.
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      if (find.byType(PsSpinner).evaluate().isEmpty) break;
    }
    expect(find.byType(PsSpinner), findsNothing);
    expect(find.text('Desk'), findsOneWidget);
  });

  testWidgets('Computers: a list that couldn\'t load says why, with Try '
      'Again, above the ways to add', (tester) async {
    final fake = await open(
      tester,
      const HostsScreen(),
      before: (f) => f.failing.add('/api/devices'),
    );
    final server = AppScope.of(tester.element(find.byType(HostsScreen)))
        .server!;
    await tester.runAsync(server.refresh);
    await tester.pumpAndSettle();
    expect(
      find.text('Couldn\'t load this: database is locked'),
      findsOneWidget,
    );
    expect(find.text('Try Again'), findsOneWidget);
    // What doesn't need the server can still be added.
    expect(find.text('Nothing Here Yet'), findsOneWidget);
    // The server is back: Try Again brings its computers.
    fake.failing.clear();
    await tester.tap(find.text('Try Again'));
    await settle(tester);
    await tester.runAsync(server.refresh);
    await tester.pumpAndSettle();
    expect(find.text('Desk'), findsOneWidget);
    expect(find.textContaining('Couldn\'t load this'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('Computers: a server with none, and none saved here, is '
      "an admin's Add This Computer, as the web console's", (tester) async {
    final fake = await open(
      tester,
      const HostsScreen(),
      settles: false,
      before: (f) => f.devices = <Map<String, Object?>>[],
    );
    final server = AppScope.of(tester.element(find.byType(HostsScreen)))
        .server!;
    await tester.runAsync(server.refresh);
    // It waits with a pulse, which never settles.
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Add This Computer'), findsOneWidget);
    expect(find.text('Nothing Here Yet'), findsNothing);
    // Its link made at once, Home and connecting right away, as the web's.
    expect(
      fake.changes.where((c) => c.$2 == '/api/join-links').single.$3,
      '{"group":"Home","access":"unattended"}',
    );
    expect(find.textContaining('http://srv/join/J1'), findsWidgets);
    expect(find.text('Waiting for this computer to check in…'), findsOneWidget);
    for (final other in <String>[
      'Another Computer',
      'A Machine Without the Agent',
    ]) {
      expect(find.text(other), findsOneWidget);
    }
    // Set aside, nothing is left over: Add's choices.
    await tester.pumpWidget(const SizedBox());
  });

  Future<(_Fake, PeriscopeServer)> openFirst(
    WidgetTester tester, {
    Widget screen = const HostsScreen(),
  }) async {
    final fake = await open(
      tester,
      screen,
      settles: false,
      before: (f) => f.devices = <Map<String, Object?>>[],
    );
    final server = AppScope.of(tester.element(find.byType(HostsScreen)))
        .server!;
    await tester.runAsync(server.refresh);
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Add This Computer'), findsOneWidget);
    return (fake, server);
  }

  int asked(_Fake fake) =>
      fake.requests.where((r) => r.url.path == '/api/join-links/J1').length;

  testWidgets('Computers: signed out, Add This Computer goes, and stops '
      'asking after its link', (tester) async {
    final (_, server) = await openFirst(tester);
    await tester.runAsync(server.signOut);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Add This Computer'), findsNothing);
    expect(find.textContaining('http://srv/join/J1'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Computers: Add This Computer waits quietly while the app is '
      'in the background', (tester) async {
    final (fake, _) = await openFirst(tester);
    final before = asked(fake);
    await tester.pump(const Duration(seconds: 4));
    expect(asked(fake), greaterThan(before));
    for (final s in <AppLifecycleState>[
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    final away = asked(fake);
    await tester.pump(const Duration(seconds: 10));
    expect(asked(fake), away);
    for (final s in <AppLifecycleState>[
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump(const Duration(seconds: 3));
    expect(asked(fake), greaterThan(away));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Computers: Add This Computer waits quietly under another '
      'place', (tester) async {
    final (fake, _) = await openFirst(
      tester,
      screen: const _TickerSwitch(child: HostsScreen()),
    );
    final hosts = tester.element(find.byType(HostsScreen));
    // As FadeIndexedStack hides a place: its tickers off.
    final under = tester.state<_TickerSwitchState>(
      find.byType(_TickerSwitch),
    );
    under.set(false);
    await tester.pump();
    final away = asked(fake);
    await tester.pump(const Duration(seconds: 10));
    expect(asked(fake), away);
    under.set(true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(asked(fake), greaterThan(away));
    expect(hosts.mounted, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Computers: a server with none, and none saved here, is the '
      "empty page for a member", (tester) async {
    await open(
      tester,
      const HostsScreen(),
      role: 'member',
      before: (f) => f.devices = <Map<String, Object?>>[],
    );
    final server = AppScope.of(tester.element(find.byType(HostsScreen)))
        .server!;
    await tester.runAsync(server.refresh);
    await tester.pumpAndSettle();
    expect(find.text('Add This Computer'), findsNothing);
    expect(find.text('Nothing Here Yet'), findsOneWidget);
    expect(find.byType(PsSpinner), findsNothing);
    expect(find.textContaining('Couldn\'t load this'), findsNothing);
  });

  testWidgets('Computers: an admin whose only computers are other '
      'people\'s sees them, not No Matches', (tester) async {
    await open(
      tester,
      const HostsScreen(),
      before: (f) => f.devices = <Map<String, Object?>>[
        <String, Object?>{
          ..._Fake.desk,
          'owner': 'Ann',
          'owner_id': 2,
          'mine': false,
          'manage': true,
        },
      ],
    );
    final server = AppScope.of(tester.element(find.byType(HostsScreen)))
        .server!;
    await tester.runAsync(server.refresh);
    await tester.pumpAndSettle();
    expect(find.text('Desk'), findsOneWidget);
    expect(find.text('No matches'), findsNothing);
    expect(find.text('Clear Filters'), findsNothing);
  });

  group('Power for a computer goes through its agent', () {
    // Where the keys trusted on this device are kept (the way over SSH).
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    setUp(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(paths, (_) async => dir.path),
    );
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(paths, null),
    );

    Future<_Fake> openWith(
      WidgetTester tester,
      Map<String, Object?> desk,
    ) async {
      final fake = await open(
        tester,
        const HostsScreen(),
        before: (f) => f.devices = <Map<String, Object?>>[
          <String, Object?>{..._Fake.desk, ...desk},
        ],
      );
      final server = AppScope.of(tester.element(find.byType(HostsScreen)))
          .server!;
      await tester.runAsync(server.refresh);
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Desk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Power'));
      await settle(tester);
      return fake;
    }

    testWidgets('all three, no SSH login asked for; Restart is confirmed, '
        'sent to the server and said', (tester) async {
      final fake = await openWith(tester, <String, Object?>{
        'power': true,
        'runs_as': 'service',
      });
      expect(find.text('Power: Desk'), findsOneWidget);
      expect(find.text('Through Periscope Agent'), findsOneWidget);
      expect(find.text('Sleep'), findsOneWidget);
      expect(find.text('Shut Down'), findsOneWidget);
      expect(find.textContaining('Add an SSH login'), findsNothing);
      // The service can: no warning that its system may refuse.
      expect(find.textContaining('may refuse'), findsNothing);
      await tester.tap(find.text('Restart'));
      await tester.pumpAndSettle();
      expect(find.text('Restart Desk?'), findsOneWidget);
      expect(
        find.text('Anything unsaved on it is lost, for anyone using it.'),
        findsOneWidget,
      );
      expect(
        fake.changes.where((c) => c.$2.endsWith('/power')),
        isEmpty,
        reason: 'nothing is sent before the question is answered',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Restart'));
      await settle(tester);
      expect(fake.changes.where((c) => c.$2.endsWith('/power')).single, (
        'POST',
        '/api/devices/1/power',
        '{"action":"restart"}',
      ));
      expect(find.text('Desk is restarting.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('Sleep goes at once; an agent that isn\'t the service is '
        'said to be one the system may refuse, and its refusal is shown in '
        'the server\'s words', (tester) async {
      final fake = await openWith(tester, <String, Object?>{
        'power': true,
        'runs_as': 'person',
      });
      expect(find.textContaining('so its system may refuse'), findsOneWidget);
      fake.refusing['/api/devices/1/power'] =
          'Desk wouldn\'t go to sleep: its agent runs as the person signed in '
          'there.';
      await tester.tap(find.text('Sleep'));
      await settle(tester);
      expect(
        find.textContaining('Desk wouldn\'t go to sleep: its agent runs as'),
        findsOneWidget,
      );
      expect(find.text('Desk is going to sleep.'), findsNothing);
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('the panel stays open saying it\'s asking; a refusal is '
        'said in it with Close and Try Again, as the web console\'s', (
      tester,
    ) async {
      final fake = await openWith(tester, <String, Object?>{
        'power': true,
        'runs_as': 'service',
      });
      int asked() =>
          fake.requests.where((r) => r.url.path.endsWith('/power')).length;
      fake.refusing['/api/devices/1/power'] = 'Desk\'s system said no.';
      fake.holdPower = Completer<void>();
      await tester.tap(find.text('Sleep'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(find.text('Power: Desk'), findsOneWidget);
      expect(find.text('Asking Desk…'), findsOneWidget);
      expect(find.text('Shut Down'), findsNothing);
      fake.holdPower!.complete();
      fake.holdPower = null;
      await settle(tester);
      // Still the panel, with why, and nothing said as done.
      expect(find.text('Power: Desk'), findsOneWidget);
      expect(find.text('Desk\'s system said no.'), findsOneWidget);
      expect(find.text('Asking Desk…'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Close'), findsOneWidget);
      expect(find.text('Desk is going to sleep.'), findsNothing);
      expect(asked(), 1);
      // Try Again asks again (not confirmed again), and done closes it.
      fake.refusing.remove('/api/devices/1/power');
      await tester.tap(find.widgetWithText(FilledButton, 'Try Again'));
      await settle(tester);
      expect(asked(), 2);
      expect(find.text('Power: Desk'), findsNothing);
      expect(find.text('Desk is going to sleep.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('Close after a refusal closes the panel, nothing more said', (
      tester,
    ) async {
      final fake = await openWith(tester, <String, Object?>{
        'power': true,
        'runs_as': 'service',
      });
      fake.refusing['/api/devices/1/power'] = 'Desk\'s system said no.';
      await tester.tap(find.text('Restart'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restart'));
      await settle(tester);
      expect(find.text('Desk\'s system said no.'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Close'));
      await settle(tester);
      expect(find.text('Power: Desk'), findsNothing);
      expect(find.text('Desk\'s system said no.'), findsNothing);
      expect(
        fake.requests.where((r) => r.url.path.endsWith('/power')),
        hasLength(1),
      );
    });

    testWidgets('an agent too old for it says to update the agent', (
      tester,
    ) async {
      await openWith(tester, <String, Object?>{'runs_as': 'person'});
      expect(
        find.text(
          'Desk\'s agent is too old for Power. Update the agent, then try '
          'again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Sleep'), findsNothing);
      expect(find.text('Add SSH Login'), findsNothing);
    });

    // The computers' address in the server's list is the server's own
    // (http://srv): an SSH login saved there is the server's machine.
    Future<void> saveSsh(WidgetTester tester, String label, String address) =>
        tester.runAsync(
          () => AppScope.of(tester.element(find.byType(Scaffold).first))
              .hosts
              .add(
                label: label,
                address: address,
                protocol: Protocol.ssh,
                port: 22,
                username: 'jay',
              ),
        ).then((_) {});

    Future<_Fake> openOffline(
      WidgetTester tester, {
      void Function(_Fake fake)? before,
      List<(String, String)> ssh = const <(String, String)>[],
    }) async {
      final fake = await open(
        tester,
        const HostsScreen(),
        before: (f) {
          f.devices = <Map<String, Object?>>[
            <String, Object?>{..._Fake.desk, 'online': false, 'power': true},
          ];
          before?.call(f);
        },
      );
      for (final (label, address) in ssh) {
        await saveSsh(tester, label, address);
      }
      final server = AppScope.of(tester.element(find.byType(HostsScreen)))
          .server!;
      await tester.runAsync(server.refresh);
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Desk').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Power'));
      await settle(tester);
      return fake;
    }

    testWidgets('offline, the SSH login at the server\'s address is never '
        'the way: the computer\'s own address on its network is', (
      tester,
    ) async {
      await openOffline(
        tester,
        ssh: <(String, String)>[('Server Box', 'srv'), ('Desk SSH', '192.0.2.5')],
      );
      expect(find.text('Over SSH, through Desk SSH'), findsOneWidget);
      expect(find.text('Over SSH, through Server Box'), findsNothing);
      expect(find.text('Shut Down'), findsOneWidget);
    });

    testWidgets('offline with only the server\'s SSH login: no way offered, '
        'the agent is said to be offline', (tester) async {
      await openOffline(
        tester,
        ssh: <(String, String)>[('Server Box', 'srv')],
      );
      expect(find.text('Over SSH, through Server Box'), findsNothing);
      expect(find.text('Shut Down'), findsNothing);
      expect(
        find.text('Desk is offline, so its agent can\'t be asked.'),
        findsOneWidget,
      );
    });

    testWidgets('offline and its page unreadable or without an address: '
        'never the server\'s SSH login', (tester) async {
      await openOffline(
        tester,
        before: (f) => f.failing.add('/api/devices/1'),
        ssh: <(String, String)>[('Server Box', 'srv')],
      );
      expect(find.text('Over SSH, through Server Box'), findsNothing);
      expect(find.text('Shut Down'), findsNothing);
      expect(
        find.text('Desk is offline, so its agent can\'t be asked.'),
        findsOneWidget,
      );
    });

    testWidgets('from its page, offline: the same, never the server\'s SSH '
        'login', (tester) async {
      await open(
        tester,
        const ComputerScreen(1),
        before: (f) {
          f.devices = <Map<String, Object?>>[
            <String, Object?>{..._Fake.desk, 'online': false, 'power': true},
          ];
          f.deskPage = <String, Object?>{'online': false, 'power': true};
        },
      );
      await saveSsh(tester, 'Server Box', 'srv');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Power'));
      await tester.tap(find.widgetWithText(FilledButton, 'Power'));
      await settle(tester);
      expect(find.text('Power: Desk'), findsOneWidget);
      expect(find.text('Over SSH, through Server Box'), findsNothing);
      expect(find.text('Shut Down'), findsNothing);
      expect(
        find.text('Desk is offline, so its agent can\'t be asked.'),
        findsOneWidget,
      );
    });

    testWidgets('from a session to the computer (no device passed): the '
        'same', (tester) async {
      await open(
        tester,
        const HostsScreen(),
        before: (f) => f.devices = <Map<String, Object?>>[
          <String, Object?>{..._Fake.desk, 'online': false, 'power': true},
        ],
      );
      await saveSsh(tester, 'Server Box', 'srv');
      final scope = AppScope.of(tester.element(find.byType(HostsScreen)));
      await tester.runAsync(scope.server!.refresh);
      final desk = scope.server!.hosts.single;
      expect(desk.address, 'srv');
      unawaited(showPower(tester.element(find.byType(HostsScreen)), desk));
      await settle(tester);
      expect(find.text('Over SSH, through Server Box'), findsNothing);
      expect(
        find.text('Desk is offline, so its agent can\'t be asked.'),
        findsOneWidget,
      );
    });

    testWidgets('through the agent, only the computer\'s own sessions are '
        'warned about and closed (its saved hosts too), not the server\'s '
        'machine\'s', (tester) async {
      final fake = await open(
        tester,
        const HostsScreen(),
        before: (f) => f.devices = <Map<String, Object?>>[
          <String, Object?>{
            ..._Fake.desk,
            'power': true,
            'runs_as': 'service',
            'lan': <String>['192.0.2.5'],
          },
        ],
      );
      await saveSsh(tester, 'Server Box', 'srv');
      final scope = AppScope.of(tester.element(find.byType(HostsScreen)));
      await tester.runAsync(
        () => scope.hosts.add(
          label: 'Desk RDP',
          address: '192.0.2.5',
          protocol: Protocol.rdp,
          port: 3389,
        ),
      );
      await tester.runAsync(scope.server!.refresh);
      await tester.pumpAndSettle();
      final box = scope.hosts.hosts.firstWhere((h) => h.label == 'Server Box');
      final rdp = scope.hosts.hosts.firstWhere((h) => h.label == 'Desk RDP');
      final desk = scope.server!.hosts.single;
      final boxSession = scope.sessions.open(box, SessionKind.terminal);
      unawaited(showPower(tester.element(find.byType(HostsScreen)), desk));
      await settle(tester);
      expect(
        find.text(
          'Sleep and Shut Down close open sessions to it first. After a '
          'restart, they come back by themselves.',
        ),
        findsNothing,
        reason: 'no session to Desk itself is open',
      );
      Navigator.of(tester.element(find.text('Power: Desk'))).pop();
      await tester.pumpAndSettle();
      final rdpSession = scope.sessions.open(rdp, SessionKind.desktop);
      unawaited(showPower(tester.element(find.byType(HostsScreen)), desk));
      await settle(tester);
      expect(
        find.text(
          'Sleep and Shut Down close open sessions to it first. After a '
          'restart, they come back by themselves.',
        ),
        findsOneWidget,
        reason: 'a saved host that is Desk',
      );
      Navigator.of(tester.element(find.text('Power: Desk'))).pop();
      await tester.pumpAndSettle();
      final deskSession = scope.sessions.open(desk, SessionKind.desktop);
      unawaited(showPower(tester.element(find.byType(HostsScreen)), desk));
      await settle(tester);
      await tester.tap(find.text('Restart'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restart'));
      await settle(tester);
      expect(fake.changes.where((c) => c.$2.endsWith('/power')), hasLength(1));
      final left = scope.sessions.sessions.map((s) => s.id).toList();
      expect(left, contains(boxSession.id));
      // Its own session stays on its Restarting page, which reconnects.
      expect(left, contains(deskSession.id));
      expect(left, isNot(contains(rdpSession.id)));
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('a computer gone offline before answering was asked, not '
        'done: said so, and its sessions are left alone', (tester) async {
      final fake = await open(
        tester,
        const HostsScreen(),
        before: (f) {
          f.devices = <Map<String, Object?>>[
            <String, Object?>{..._Fake.desk, 'power': true, 'runs_as': 'service'},
          ];
          f.powerAnswer = <String, Object?>{'ok': true, 'answered': false};
        },
      );
      final scope = AppScope.of(tester.element(find.byType(HostsScreen)));
      await tester.runAsync(scope.server!.refresh);
      await tester.pumpAndSettle();
      final desk = scope.server!.hosts.single;
      final session = scope.sessions.open(desk, SessionKind.desktop);
      unawaited(showPower(tester.element(find.byType(HostsScreen)), desk));
      await settle(tester);
      await tester.tap(find.text('Sleep'));
      await settle(tester);
      expect(fake.changes.where((c) => c.$2.endsWith('/power')), hasLength(1));
      expect(
        find.text('Sleep was asked; Desk went offline before answering.'),
        findsOneWidget,
      );
      expect(find.text('Desk is going to sleep.'), findsNothing);
      expect(scope.sessions.sessions.map((s) => s.id), contains(session.id));
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('an old agent that is the service still restarts', (
      tester,
    ) async {
      await openWith(tester, <String, Object?>{'runs_as': 'service'});
      expect(find.text('Restart'), findsOneWidget);
      expect(find.text('Sleep'), findsNothing);
      expect(find.text('Shut Down'), findsNothing);
      expect(
        find.textContaining('too old to put it to sleep or shut it down'),
        findsOneWidget,
      );
    });
  });

  testWidgets('Computers: tapping an asleep computer wakes it, then connects', (
    tester,
  ) async {
    final fake = await open(tester, const HostsScreen());
    await tester.runAsync(
      () =>
          AppScope.of(tester.element(find.byType(HostsScreen))).server!
              .refresh(),
    );
    await settle(tester);
    await tester.tap(find.text('Laptop'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // Wake and Connect's dialog: Cancel, or Connect Anyway while it waits.
    expect(find.text('Waking Laptop'), findsOneWidget);
    expect(find.text('Connect Anyway'), findsOneWidget);
    await settle(tester);
    expect(fake.changes.first.$2, '/api/devices/2/wake');
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Computers: Select All and the bar act only on what is shown', (
    tester,
  ) async {
    final fake = await open(tester, const HostsScreen());
    await tester.runAsync(
      () =>
          AppScope.of(tester.element(find.byType(HostsScreen))).server!
              .refresh(),
    );
    await settle(tester);
    // Both picked, then a filter that hides one.
    await tester.longPress(find.text('Laptop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select All'));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'tag:office');
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Wake'));
    await settle(tester);
    expect(fake.changes.last, (
      'POST',
      '/api/devices/bulk',
      '{"ids":[1],"action":"wake"}',
    ));
  });

  testWidgets('Computers: a bulk Add Tag takes a tag as long as the server '
      'keeps', (tester) async {
    final fake = await open(tester, const HostsScreen());
    await tester.runAsync(
      () =>
          AppScope.of(tester.element(find.byType(HostsScreen))).server!
              .refresh(),
    );
    await settle(tester);
    await tester.longPress(find.text('Laptop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.text('Add Tag'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'upstairs-office-by-the-window-desk-no-12',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(fake.changes.last, (
      'POST',
      '/api/devices/bulk',
      '{"ids":[2],"action":"tag_add","tag":"upstairs-office-by-the-window-desk-no-12"}',
    ));
  });

  testWidgets('Computers: a bulk Wake says Waking on each card, then how it '
      'ended in one notice', (tester) async {
    final fake = await open(
      tester,
      const HostsScreen(),
      before: (f) => f.devices = <Map<String, Object?>>[
        {..._Fake.desk, 'online': false, 'can_wake': true},
        _Fake.laptop,
      ],
    );
    final server = AppScope.of(tester.element(find.byType(HostsScreen))).server!;
    await tester.runAsync(server.refresh);
    await settle(tester);
    await tester.longPress(find.text('Laptop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select All'));
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'Wake'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    expect(fake.changes.last.$3, '{"ids":[1,2],"action":"wake"}');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Waking…'), findsNWidgets(2));
    // Neither comes up: after a minute and a half, one notice for both.
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    expect(find.text("Desk and Laptop haven't answered yet."), findsOneWidget);
    expect(find.text('Wake Again'), findsOneWidget);
    expect(find.text('Waking…'), findsNothing);
    await tester.pump(const Duration(seconds: 12));
  });

  testWidgets('Computers: a card says whose it is, its tags narrow the '
      'list, and an admin updates its agent from it', (tester) async {
    final fake = await open(tester, const HostsScreen());
    final server = AppScope.of(tester.element(find.byType(HostsScreen)))
        .server!;
    await tester.runAsync(server.refresh);
    await settle(tester);
    // Shared with one person, on its own line, as the web's card.
    expect(find.text('Shared with 1 person'), findsWidgets);
    // Its tag is a filter: pressed, only what has it shows.
    // (The card's; the filter row's chip says the same.)
    await tester.tap(find.text('office').last);
    await tester.pump();
    expect(find.text('Laptop'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      'tag:office',
    );
    await tester.tap(find.text('office').last);
    await tester.pump();
    expect(find.text('Laptop'), findsOneWidget);
    // Behind and online, for an admin: Update Agent on the card, then
    // Updating… until the agent says how it's going.
    expect(find.text('Update Agent'), findsOneWidget);
    expect(
      find.byTooltip('Update Periscope Agent (Now 0.1.0)'),
      findsOneWidget,
    );
    await tester.tap(find.text('Update Agent'));
    await settle(tester);
    expect(fake.changes.last, (
      'POST',
      '/api/deploy/update',
      '{"devices":[1]}',
    ));
    expect(find.text('Updating…'), findsOneWidget);
    expect(server.updatingAgent(1), isTrue);
    // Not offered again from its menu meanwhile.
    await tester.longPress(find.text('Desk'));
    await tester.pumpAndSettle();
    expect(find.text('Update Agent'), findsNothing);
    expect(find.text('Remove'), findsOneWidget);
    // Removing one asks one computer's way: its name, and Uninstall.
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove Desk?'), findsOneWidget);
    expect(find.text('Also uninstall Periscope Agent from it'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await settle(tester);
    expect(fake.changes.last.$1, 'DELETE');
    expect(fake.changes.last.$2, '/api/devices/1');
    server.markUpdating(1, on: false);
  });

  testWidgets("a computer's page turns Lock on Disconnect on for it", (
    tester,
  ) async {
    final fake = await open(tester, const _Launcher());
    await tester.tap(find.text('Desk Page'));
    await settle(tester);
    final row = find.ancestor(
      of: find.text('Lock on Disconnect'),
      matching: find.byType(SettingsRow),
    );
    await tester.scrollUntilVisible(
      find.text('Lock on Disconnect'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining('Locks the computer when the last person'),
      findsOneWidget,
    );
    await tester.tap(find.descendant(of: row, matching: find.byType(Switch)));
    await tester.pump();
    await settle(tester);
    // Its agent answers with what it can do; the page reads it again.
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(
      fake.changes,
      contains(('POST', '/api/devices/1/lock-on-disconnect', '{"on":true}')),
    );
  });

  testWidgets("a computer's notes that didn't save stay in their dialog, "
      'with why', (tester) async {
    final fake = await open(tester, const _Launcher(), phone: true);
    await tester.tap(find.text('Desk Page'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('Under the desk'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Under the desk'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Notes'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Under the desk, left side',
    );
    fake.refusingWrites['/api/devices/1'] = 'database is locked';
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(find.text('Edit Notes'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('database is locked'),
      ),
      findsOneWidget,
    );
    expect(find.text('Under the desk, left side'), findsOneWidget);
    // Saved the second time: closed, and said.
    fake.refusingWrites.clear();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(find.text('Edit Notes'), findsNothing);
    expect(
      fake.changes.last,
      ('PATCH', '/api/devices/1', '{"notes":"Under the desk, left side"}'),
    );
  });

  testWidgets('a computer\'s page: what it is, a tag, its history', (
    tester,
  ) async {
    final fake = await open(tester, const _Launcher());
    await tester.tap(find.text('Desk Page'));
    await settle(tester);
    expect(find.text('Under the desk'), findsOneWidget);
    expect(find.text('Ryzen 9, 16 cores'), findsOneWidget);
    expect(find.text('Out of Date'), findsOneWidget);
    expect(find.text('Update Agent'), findsOneWidget);
    expect(find.text('Runs As'), findsOneWidget);
    expect(find.textContaining('This Person: limited'), findsOneWidget);
    // Linux: upgraded at the computer, so the command, not a button.
    expect(find.text('periscope-agent install-service'), findsOneWidget);
    expect(find.text('Upgrade to Full Access'), findsNothing);
    expect(find.text('Leave a Note'), findsOneWidget);
    expect(find.text('Vic'), findsOneWidget);
    // Typed in place, Enter adds it (no dialog).
    final tagField = find.widgetWithText(TextField, 'Add');
    await tester.ensureVisible(tagField);
    // As long as the server keeps one (devices.rs TAG_LEN), not cut short.
    await tester.enterText(tagField, 'upstairs-office-by-the-window-desk-no-12');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(fake.changes.last, (
      'PATCH',
      '/api/devices/1',
      '{"tags":["office","upstairs-office-by-the-window-desk-no-12"]}',
    ));
    await tester.scrollUntilVisible(
      find.textContaining('Jay changed Desk'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining('Pixel connected to Desk, through the server'),
      findsOneWidget,
    );
  });

  testWidgets("a help session's page has no Access: it's no one's to keep "
      'or share (the web\'s tests/device-access.test.mjs)', (tester) async {
    await open(
      tester,
      const _Launcher(),
      before: (f) => f.deskPage = <String, Object?>{'temporary': true},
    );
    await tester.tap(find.text('Desk Page'));
    await settle(tester);
    expect(find.text('Help Session'), findsOneWidget);
    expect(find.text('Access'), findsNothing);
    expect(find.text('Owner'), findsNothing);
    expect(find.text('Shared With'), findsNothing);
    // Nor Leave a Note: its notes would go with the help session (the
    // web's DeviceDetail the same).
    expect(find.text('Leave a Note'), findsNothing);
  });

  testWidgets("a computer's page keeps itself current, and says when that "
      'fails over what it last had', (tester) async {
    final failing = <String>{};
    final fake = await open(tester, const _Launcher(), failing: failing);
    await tester.tap(find.text('Desk Page'));
    await settle(tester);
    // As the web's page: Rename, and Logs with Get Logs.
    expect(find.byTooltip('Rename'), findsOneWidget);
    expect(find.text('Logs'), findsOneWidget);
    expect(find.text('Get Logs'), findsOneWidget);
    int asked() =>
        fake.requests.where((r) => r.url.path == '/api/devices/1').length;
    final before = asked();
    // Every 5 s while it's in sight.
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(asked(), greaterThan(before));
    // A reload that fails: said, with Try Again, over the page it had.
    failing.add('/api/devices/1');
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text("Couldn't load this: database is locked"), findsOneWidget);
    expect(find.text('Under the desk'), findsOneWidget);
    failing.clear();
    await tester.tap(
      find.descendant(
        of: find.byType(LoadErrorBanner),
        matching: find.text('Try Again'),
      ),
    );
    await settle(tester);
    expect(find.text("Couldn't load this: database is locked"), findsNothing);
    // Gone from sight: no more asking. Back is the page's own link.
    final back = find.descendant(
      of: find.byType(BackLink),
      matching: find.text('Computers'),
    );
    await tester.ensureVisible(back);
    await tester.pump();
    await tester.tap(back);
    await settle(tester);
    expect(find.text('Desk Page'), findsOneWidget);
    await settle(tester);
    final gone = asked();
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
    expect(asked(), gone);
  });

  testWidgets('sharing a computer sends who and what each may do', (
    tester,
  ) async {
    final fake = await open(tester, const _Launcher());
    await tester.tap(find.text('Desk Page'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('Shared With'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Shared With'));
    await settle(tester);
    expect(find.text('Share Desk'), findsOneWidget);
    // Vic is on with Control and Files, Wes off; the owner isn't listed.
    expect(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('Jay')),
      findsNothing,
    );
    await tester.tap(find.text('Wes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await settle(tester);
    final put = fake.changes.last;
    expect(put.$1, 'PUT');
    expect(put.$2, '/api/devices/1/shares');
    expect(jsonDecode(put.$3)['rights'], {'2': 3, '3': 7});
  });

  testWidgets('sharing a folder of hosts sends who', (tester) async {
    final fake = await open(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              showShareFolder(context, AppScope.of(context).server!, 'Lab'),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await settle(tester);
    expect(find.text('Share Lab'), findsOneWidget);
    // Vic is on already; the signed-in person isn't listed.
    expect(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('Jay')),
      findsNothing,
    );
    await tester.tap(find.text('Wes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await settle(tester);
    final put = fake.changes.last;
    expect(put.$2, '/api/hosts-folders/share');
    final body = jsonDecode(put.$3) as Map;
    expect(body['name'], 'Lab');
    expect(body['everyone'], false);
    expect((body['users'] as List).toSet(), {2, 3});
  });

  testWidgets('a session the server dropped can be signed in again', (
    tester,
  ) async {
    final fake = await open(tester, const _Launcher());
    fake.unauthorized = true;
    await tester.tap(find.text('Desk Page'));
    await settle(tester);
    // Not a dead end: the way back in is right there.
    expect(find.text('Sign In Again'), findsOneWidget);
    await tester.tap(find.text('Sign In Again'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In to a Server'), findsOneWidget);
  });

  testWidgets('an offline server computer can be woken from its sheet', (
    tester,
  ) async {
    late HostAction chosen;
    final fake = await open(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            final server = AppScope.of(context).server!;
            await server.refresh();
            final laptop = server.hosts.firstWhere((h) => h.label == 'Laptop');
            if (!context.mounted) return;
            chosen = (await showHostActions(
              context,
              host: laptop,
              status: Reachability.unreachable,
            ))!;
          },
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await settle(tester);
    // Wake is offered, and the computer's own page is a row away; no
    // Connect while it's off (the web's menu neither).
    expect(find.text('Wake'), findsOneWidget);
    expect(find.text('Computer Page'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
    await tester.tap(find.text('Wake'));
    await tester.pumpAndSettle();
    expect(chosen, HostAction.wake);
    expect(fake.changes, isEmpty);
  });

  testWidgets('Sessions: yours, then everyone on the server', (tester) async {
    await open(tester, SessionsOverview(active: true, onShowHosts: () {}));
    expect(find.text('Yours'), findsOneWidget);
    expect(find.text('Nothing Open'), findsOneWidget);
    expect(find.text('Everyone'), findsOneWidget);
    expect(find.text('Pixel'), findsOneWidget);
  });

  testWidgets('Files lists the server\'s computers, on ones first', (
    tester,
  ) async {
    await open(tester, const FilesHome());
    expect(find.text('On Home Lab'), findsOneWidget);
    // Both, as the web console lists them: the one that's on opens, the
    // one that's off is shown with why it can't.
    final desk = tester.widget<ListTile>(
      find.ancestor(of: find.text('Desk'), matching: find.byType(ListTile)),
    );
    final laptop = tester.widget<ListTile>(
      find.ancestor(of: find.text('Laptop'), matching: find.byType(ListTile)),
    );
    expect(desk.enabled, isTrue);
    expect(laptop.enabled, isFalse);
    expect(find.textContaining('Offline'), findsOneWidget);
    final order = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .where((d) => d == 'Desk' || d == 'Laptop')
        .toList();
    expect(order, <String>['Desk', 'Laptop']);
    // One readable list, as the web's: its system said whole in the normal
    // font (not "Opens its files over a session with …" in mono), a caret
    // on the one that opens, none on the one that can't.
    final sub = tester.widget<Text>(find.text('Arch Linux'));
    expect(sub.style?.fontFamily, isNot(Tk.monoFont));
    expect(sub.overflow, isNot(TextOverflow.ellipsis));
    expect(desk.trailing, isA<Icon>().having((i) => i.icon, 'icon', PsIcons.caretRight));
    expect(laptop.trailing, isNull);
    expect(tester.getSize(find.byType(ListTile).first).width, lessThanOrEqualTo(760));
  });

  testWidgets('a saved host and its server computer offer each other', (
    tester,
  ) async {
    Host? mine;
    await open(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showHostActions(
            context,
            host: mine!,
            status: Reachability.reachable,
          ),
          child: const Text('Open'),
        ),
      ),
    );
    final scope = AppScope.of(tester.element(find.text('Open')));
    await tester.runAsync(() async {
      await scope.hosts.load();
      mine = await scope.hosts.add(
        label: 'Desk',
        address: '192.0.2.2',
        protocol: Protocol.rdp,
      );
      await scope.server!.refresh();
    });
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Connect Through Home Lab'), findsOneWidget);
  });

  testWidgets('the web console offer is a card that comes once, and yes '
      'turns it on', (tester) async {
    // Shown afresh each time n changes, as on a new visit to Account.
    final n = ValueNotifier<int>(0);
    addTearDown(n.dispose);
    await open(
      tester,
      Scaffold(
        body: ValueListenableBuilder<int>(
          valueListenable: n,
          builder: (_, v, _) => v == 0
              ? const SizedBox(key: ValueKey<String>('none'))
              : WebHostsOffer(key: ValueKey<int>(v)),
        ),
      ),
    );
    final scope = AppScope.of(
      tester.element(find.byKey(const ValueKey<String>('none'))),
    );
    await tester.runAsync(() async {
      await scope.hosts.load();
      await scope.hosts.add(
        label: 'Pi',
        address: '192.0.2.7',
        protocol: Protocol.ssh,
      );
    });
    n.value = 1;
    await settle(tester);
    // A card in the page, not a dialog in the way.
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Show Your Hosts in the Web Console?'), findsOneWidget);
    await tester.tap(find.text('Show My Hosts'));
    // Its answers are saved to disk, one after another.
    for (var i = 0; i < 6; i++) {
      await settle(tester);
    }
    expect(find.text('Show Your Hosts in the Web Console?'), findsNothing);
    expect(scope.settings.syncWeb, isTrue);
    expect(scope.settings.webHostsAsked, isTrue);
    // Not again.
    n.value = 2;
    await settle(tester);
    expect(find.text('Show Your Hosts in the Web Console?'), findsNothing);
  });

  testWidgets('Not Now puts the web console offer away for good', (
    tester,
  ) async {
    final n = ValueNotifier<int>(0);
    addTearDown(n.dispose);
    await open(
      tester,
      Scaffold(
        body: ValueListenableBuilder<int>(
          valueListenable: n,
          builder: (_, v, _) => v == 0
              ? const SizedBox(key: ValueKey<String>('none'))
              : WebHostsOffer(key: ValueKey<int>(v)),
        ),
      ),
    );
    final scope = AppScope.of(
      tester.element(find.byKey(const ValueKey<String>('none'))),
    );
    await tester.runAsync(() async {
      await scope.hosts.load();
      await scope.hosts.add(
        label: 'Pi',
        address: '192.0.2.7',
        protocol: Protocol.ssh,
      );
    });
    n.value = 1;
    await settle(tester);
    await tester.tap(find.text('Not Now'));
    for (var i = 0; i < 4; i++) {
      await settle(tester);
    }
    expect(find.text('Show Your Hosts in the Web Console?'), findsNothing);
    expect(scope.settings.webHostsAsked, isTrue);
    expect(scope.settings.syncWeb, isFalse);
    n.value = 2;
    await settle(tester);
    expect(find.text('Show Your Hosts in the Web Console?'), findsNothing);
  });

  testWidgets('people: list, invite', (tester) async {
    final fake = await open(tester, const _Launcher());
    await tester.tap(find.text('People'));
    await settle(tester);
    // Their name, with You as a pill beside it (the web console's way).
    expect(find.text('Jay'), findsWidgets);
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Invite for a member'), findsOneWidget);
    // No email set up on the server: no address to type, as on the web.
    canEmail = false;
    await tester.tap(find.text('Invite Person'));
    await settle(tester);
    expect(find.text('Email (Optional)'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    canEmail = true;
    await tester.tap(find.text('Invite Person'));
    await settle(tester);
    expect(find.byType(TextField), findsOneWidget);
    // As the web's: what happens with the link before it's made, the
    // email field's hint, and Make with the invite's icon.
    expect(
      find.text(
        'They open the link, choose a name and a password, and join. It '
        'works for 7 days.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Emails them the link if the server can send email'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithIcon(FilledButton, PsIcons.userPlus),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Make Invite Link'));
    await settle(tester);
    expect(fake.changes.last.$2, '/api/invites');
    expect(find.text('http://srv/invite/n'), findsOneWidget);
    expect(find.text('The link was emailed too.'), findsOneWidget);
    // When it stops working, as the web says it.
    expect(find.textContaining('Works once, until'), findsOneWidget);
  });

  testWidgets('a person has a page: facts, computers, activity, and Make '
      'Admin asks first', (tester) async {
    final fake = await open(tester, const _Launcher());
    await tester.tap(find.text('People'));
    await settle(tester);
    await tester.tap(find.text('Vic'));
    await settle(tester);
    expect(find.text('Two-Step Verification'), findsOneWidget);
    expect(find.text('Their Computers'), findsOneWidget);
    expect(find.text('No computers of their own.'), findsOneWidget);
    expect(find.text('Recent Activity'), findsOneWidget);
    // What they did, asked of the server by who they are.
    expect(
      fake.requests.any(
        (r) =>
            r.url.path == '/api/activity' &&
            r.url.queryParameters['person'] == '2',
      ),
      isTrue,
    );
    await tester.tap(find.widgetWithText(OutlinedButton, 'Make Admin'));
    await tester.pumpAndSettle();
    expect(find.text('Make Vic an Admin?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Make Admin'));
    await settle(tester);
    expect(fake.changes.last, ('PATCH', '/api/people/2', '{"role":"admin"}'));
  });

  testWidgets("deploy: no build here isn't up to date", (tester) async {
    await open(
      tester,
      const DeployScreen(),
      before: (f) => f.deskBuild = 'no-build',
    );
    expect(find.text("0 of 1 computer is on this server's build."), findsOneWidget);
    expect(find.text('Every computer is up to date.'), findsNothing);
  });

  testWidgets('deploy: all on its build is up to date', (tester) async {
    await open(
      tester,
      const DeployScreen(),
      before: (f) => f.deskBuild = 'current',
    );
    expect(find.text('Every computer is up to date.'), findsOneWidget);
  });

  testWidgets('Remove Person says, from the server, what goes with them', (
    tester,
  ) async {
    final fake = await open(tester, const _Launcher());
    await tester.tap(find.text('People'));
    await settle(tester);
    await tester.tap(find.text('Vic'));
    await settle(tester);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Remove'));
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await settle(tester);
    expect(find.text('Remove Vic?'), findsOneWidget);
    expect(
      find.text(
        "They're signed out and their account is deleted.\n\n"
        'Their 2 deploy keys are revoked, so install links made with them '
        "stop working.\n\nThe invite they sent that hasn't been taken up "
        'stops working.\n\nThe reset link they made for someone else stops '
        'working.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Remove').last);
    await settle(tester);
    expect(fake.changes.last, ('DELETE', '/api/people/2', ''));
  });

  testWidgets('deploy: builds, behind computers, keys, update all', (
    tester,
  ) async {
    final fake = await open(tester, const _Launcher());
    await tester.tap(find.text('Deploy'));
    await settle(tester);
    expect(find.text('Linux x86_64'), findsWidgets);
    // A missing build says where to put it, as the web's.
    expect(
      find.textContaining('No build on this server. Put ', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Office rollout'), findsOneWidget);
    expect(find.textContaining('3 of 10 computers added'), findsOneWidget);
    // As the web's Deploy: the day a build was made, Update All and New
    // Key beside their headings, and a key's command right there to copy.
    expect(find.textContaining('built Sep 21, 2026'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Update All (1)'), findsOneWidget);
    expect(
      find.widgetWithText(OutlinedButton, 'New Deploy Key'),
      findsOneWidget,
    );
    expect(find.textContaining('http://srv/join/k1'), findsOneWidget);
    // As the web console's: each computer behind has its own Update, and a
    // turned-off key stays out of the way until asked for.
    expect(find.widgetWithText(OutlinedButton, 'Update'), findsOneWidget);
    // Turn Off at the top right of each key, outlined.
    expect(find.widgetWithText(OutlinedButton, 'Turn Off'), findsWidgets);
    expect(find.text('Old rollout'), findsNothing);
    await tester.tap(find.text('Show 1 Turned Off'));
    await settle(tester);
    expect(find.text('Old rollout'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Update'));
    await settle(tester);
    expect(fake.changes.last, (
      'POST',
      '/api/deploy/update',
      '{"devices":[1]}',
    ));
    await tester.tap(find.text('Update All (1)'));
    await settle(tester);
    expect(fake.changes.last, ('POST', '/api/deploy/update', '{}'));
  });

  int deploys(_Fake fake) => fake.requests
      .where((r) => r.method == 'GET' && r.url.path == '/api/deploy')
      .length;

  testWidgets('deploy: refreshes every 5 s in sight, keeping its place, and '
      'stops with the page', (tester) async {
    final fake = await open(
      tester,
      const _TickerSwitch(child: DeployScreen()),
      size: const Size(390, 700),
    );
    expect(find.widgetWithText(FilledButton, 'Update All (1)'), findsOneWidget);
    // The platform picked on a key's command, and how far down it is.
    await tester.ensureVisible(find.text('Linux').first);
    await tester.tap(find.text('Linux').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('curl -fsSL http://srv/join/k1'), findsOneWidget);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    final at = scroll.position.pixels;
    expect(at, greaterThan(0));
    final before = deploys(fake);
    fake.deskBuild = 'current';
    await tester.pump(const Duration(seconds: 5));
    expect(find.byType(PsSpinner), findsNothing);
    await settle(tester);
    expect(deploys(fake), before + 1);
    expect(find.text('Every computer is up to date.'), findsOneWidget);
    expect(find.textContaining('curl -fsSL http://srv/join/k1'), findsOneWidget);

    // Not behind another place, in the background, or under a dialog.
    final here = tester.state<_TickerSwitchState>(find.byType(_TickerSwitch));
    here.set(false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 11));
    expect(deploys(fake), before + 1);
    here.set(true);
    await tester.pump();
    for (final s in <AppLifecycleState>[
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump(const Duration(seconds: 11));
    expect(deploys(fake), before + 1);
    for (final s in <AppLifecycleState>[
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(deploys(fake), before + 2);
    // Gone: nothing asks after it (a timer left would fail the test too).
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
    expect(deploys(fake), before + 2);
  });

  testWidgets('deploy: a refresh that fails says so over what it had, until '
      'one works', (tester) async {
    final fake = await open(tester, const DeployScreen());
    fake.failing.add('/api/deploy');
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.textContaining('database is locked'), findsOneWidget);
    expect(find.text('Office rollout'), findsOneWidget);
    fake.failing.clear();
    await tester.tap(find.text('Try Again'));
    await settle(tester);
    expect(find.textContaining('database is locked'), findsNothing);
  });

  testWidgets('deploy: with every key turned off, none are there yet', (
    tester,
  ) async {
    await open(
      tester,
      const DeployScreen(),
      before: (f) => f.keysOff = true,
    );
    expect(find.text('No Deploy Keys Yet'), findsOneWidget);
    await tester.tap(find.textContaining('Turned Off'));
    await tester.pumpAndSettle();
    expect(find.text('No Deploy Keys Yet'), findsNothing);
  });

  group('Add Computer', () {
    Widget opener({bool another = false}) => Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showAddComputer(
            context,
            AppScope.of(context).server!,
            another: another,
          ),
          child: const Text('Open'),
        ),
      ),
    );

    /// Its answers in, without waiting for the pulse to stop.
    Future<void> beat(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    final desktops = TargetPlatformVariant.only(TargetPlatform.linux);

    testWidgets('on a computer: this one, its link, then Connect once it '
        'joins', variant: desktops, (tester) async {
      final fake = await open(tester, opener());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      for (final words in <String>[
        'This Computer',
        'Another Computer',
        'Many Computers',
        'Groups keep computers together: Home, Office, Family.',
        'When Someone Connects',
        'Nobody needs to be there.',
        'Someone at the computer lets each connection in.',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      await tester.tap(find.text('Ask Every Time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make Link'));
      await beat(tester);
      expect(fake.changes.last, (
        'POST',
        '/api/join-links',
        '{"group":"Home","access":"ask"}',
      ));
      expect(find.textContaining('Run this on this computer'), findsOneWidget);
      expect(find.text('Or Open This Link'), findsOneWidget);
      expect(
        find.textContaining('Works once, for one computer, until '),
        findsOneWidget,
      );
      fake.joinLink = <String, Object?>{'joined': 'Desk', 'device': 1};
      await tester.pump(const Duration(seconds: 2));
      await beat(tester);
      expect(find.text('Computer Added'), findsOneWidget);
      expect(find.text('Desk joined.'), findsOneWidget);
      expect(find.textContaining('Its agent starts on its own'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      final sessions = AppScope.of(tester.element(find.text('Open'))).sessions;
      await tester.tap(find.text('Connect'));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(sessions.sessions.single.host.id, 'server:1');
      expect(sessions.sessions.single.kind, SessionKind.desktop);
    });

    testWidgets('another computer: the link to send first', variant: desktops, (
      tester,
    ) async {
      await open(tester, opener(another: true));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make Link'));
      await beat(tester);
      expect(
        find.textContaining('Send this link to the other computer'),
        findsOneWidget,
      );
      expect(find.text('Or Run This There'), findsOneWidget);
      expect(find.text('Or Open This Link'), findsNothing);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('an expired link says so and makes another', (tester) async {
      final fake = await open(tester, opener());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make Link'));
      await beat(tester);
      fake.joinLink = <String, Object?>{'usable': false};
      await tester.pump(const Duration(seconds: 2));
      await beat(tester);
      expect(find.textContaining('This link has expired'), findsOneWidget);
      await tester.tap(find.text('Make a New Link'));
      await tester.pumpAndSettle();
      expect(find.text('Make Link'), findsOneWidget);
    });

    testWidgets('on a phone: never this one; many opens Deploy', (
      tester,
    ) async {
      await open(tester, opener(), phone: true);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('This Computer'), findsNothing);
      await tester.tap(find.text('Many Computers'));
      await tester.pumpAndSettle();
      expect(find.textContaining('A deploy key adds any number'), findsOneWidget);
      expect(find.text('Make Link'), findsNothing);
      await tester.tap(find.text('Open Deploy'));
      await settle(tester);
      expect(find.byType(DeployScreen), findsOneWidget);
    });

    testWidgets('many is only for admins', (tester) async {
      await open(tester, opener(), role: 'member');
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Admins'), findsOneWidget);
      await tester.tap(find.text('Many Computers'));
      await tester.pumpAndSettle();
      expect(find.text('Open Deploy'), findsNothing);
      expect(find.text('Make Link'), findsOneWidget);
    });
  });

  group('removing asks in one dialog that stays with why it failed', () {
    Widget opener(void Function(bool gone) then, {bool help = false}) =>
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final server = AppScope.of(context).server!;
                then(
                  await (help
                      ? endHelpSession(context, server, 1, 'Desk')
                      : removeComputer(
                          context,
                          server,
                          1,
                          'Desk',
                          online: true,
                        )),
                );
              },
              child: const Text('Open'),
            ),
          ),
        );

    for (final (help, action) in <(bool, String)>[
      (false, 'Remove'),
      (true, 'End Session'),
    ]) {
      testWidgets(action, (tester) async {
        final said = <bool>[];
        final fake = await open(
          tester,
          opener(said.add, help: help),
          before: (f) => f.refusingWrites['/api/devices/1'] = 'Not just now.',
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final go = find.widgetWithText(FilledButton, action);
        await tester.tap(go);
        await settle(tester);
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Not just now.'),
          ),
          findsOneWidget,
        );
        expect(said, isEmpty);
        fake.refusingWrites.clear();
        await tester.tap(go);
        await settle(tester);
        expect(find.byType(AlertDialog), findsNothing);
        expect(said, <bool>[true]);
        expect(fake.changes.last, ('DELETE', '/api/devices/1', ''));
        expect(
          fake.requests.last.url.queryParameters,
          help ? isEmpty : <String, String>{'uninstall': 'true'},
        );
        // Asked again and canceled: not gone.
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(said, <bool>[true, false]);
      });
    }

    testWidgets('closed while it was going, it still says how it went', (
      tester,
    ) async {
      final said = <bool>[];
      final answer = Completer<Object?>();
      await open(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => said.add(
                await confirmAndRun(
                  context,
                  title: 'Remove Desk?',
                  content: const Text('It leaves the server.'),
                  action: 'Remove',
                  run: () => answer.future,
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      // On its way out as the answer comes: nothing else is closed by it.
      answer.complete(null);
      await tester.pumpAndSettle();
      expect(said, <bool>[true]);
      expect(find.text('Open'), findsOneWidget);
    });
  });

  testWidgets('Computers: Remove for several lists six names, then how many '
      'more', (tester) async {
    await open(
      tester,
      const HostsScreen(),
      before: (f) => f.devices = <Map<String, Object?>>[
        for (var i = 1; i <= 8; i++)
          <String, Object?>{..._Fake.desk, 'id': i, 'name': 'OFFICE-PC-$i'},
      ],
    );
    final context = tester.element(find.byType(HostsScreen));
    final server = AppScope.of(context).server!;
    await tester.runAsync(server.refresh);
    await tester.pumpAndSettle();
    unawaited(
      bulkRemove(context, server, <int>[for (var i = 1; i <= 8; i++) i]),
    );
    await tester.pumpAndSettle();
    Finder inDialog(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(text),
    );
    expect(inDialog('OFFICE-PC-6'), findsOneWidget);
    expect(inDialog('OFFICE-PC-7'), findsNothing);
    expect(inDialog('and 2 more'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('Computers: Add Tag offers the tags in use, Remove Tag those on '
      'what\'s picked, each naming what it goes for', (tester) async {
    final fake = await open(tester, const HostsScreen());
    await tester.runAsync(
      () =>
          AppScope.of(tester.element(find.byType(HostsScreen))).server!
              .refresh(),
    );
    await settle(tester);
    await tester.longPress(find.text('Laptop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    Finder inDialog(Finder what) =>
        find.descendant(of: find.byType(AlertDialog), matching: what);
    await tester.tap(find.text('Remove Tag'));
    await tester.pumpAndSettle();
    // Laptop has none to take off.
    expect(inDialog(find.byType(ActionChip)), findsNothing);
    expect(
      inDialog(find.widgetWithText(FilledButton, 'Remove Tag')),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Tag'));
    await tester.pumpAndSettle();
    expect(inDialog(find.text('office, laptop')), findsOneWidget);
    expect(
      inDialog(find.textContaining('Letters, digits, dashes and dots.')),
      findsOneWidget,
    );
    expect(inDialog(find.widgetWithText(Chip, 'Laptop')), findsOneWidget);
    await tester.enterText(inDialog(find.byType(TextField)), 'zz');
    await tester.pumpAndSettle();
    expect(inDialog(find.byType(ActionChip)), findsNothing);
    await tester.enterText(inDialog(find.byType(TextField)), 'off');
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.widgetWithText(ActionChip, 'office')));
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.widgetWithText(FilledButton, 'Add Tag')));
    await settle(tester);
    expect(fake.changes.last, (
      'POST',
      '/api/devices/bulk',
      '{"ids":[2],"action":"tag_add","tag":"office"}',
    ));
  });

  testWidgets("a computer's page times: history as a moment, a run as how "
      'long ago, logging until a time of day', (tester) async {
    final now = DateTime.now();
    int secs(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;
    await open(
      tester,
      const ComputerScreen(1),
      size: const Size(900, 4000),
      before: (f) => f
        ..diagnosticsUntil = secs(DateTime(now.year, now.month, now.day, 23, 59))
        ..deskPage = <String, Object?>{
          'recent_commands': [
            {
              'id': 5,
              'by': 'Kim',
              'command': 'uname -a',
              'created': secs(now) - 310,
              'state': 'done',
              'exit': 0,
            },
          ],
        }
        ..history = <Object?>[
          {
            'at': secs(DateTime(now.year, 1, 2, 6, 34)),
            'who': 'Sam',
            'kind': 'device_changed',
            'detail': {'name': 'Desk'},
          },
          {
            'at': secs(DateTime(now.year - 1, 12, 31, 18, 5)),
            'who': 'Sam',
            'kind': 'device_changed',
            'detail': {'name': 'Desk'},
          },
        ],
    );
    expect(find.text('Kim, 5 min ago'), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'^On until 11:59\sPM, then off by itself')),
      findsOneWidget,
    );
    expect(find.text('Jan 2, 6:34 AM'), findsOneWidget);
    expect(find.text('Dec 31, ${now.year - 1}, 6:05 PM'), findsOneWidget);
  });

  testWidgets('email: turned off by saving with no server', (tester) async {
    final fake = await open(
      tester,
      const ServerAdminScreen(),
      size: const Size(1300, 2400),
    );
    await tester.tap(find.text('Email').first);
    await settle(tester);
    expect(find.textContaining('On for port 465. Off for 587'), findsOneWidget);
    await tester.enterText(fieldNamed('SMTP Server'), '');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save').first);
    await settle(tester);
    expect(fake.changes.last.$2, '/api/email');
    expect(find.text('Email is off.'), findsOneWidget);
  });

  testWidgets('backups: schedule, kept list, back up now and restore', (
    tester,
  ) async {
    final fake = await open(tester, const ServerAdminScreen());
    await tester.tap(find.text('Server Backups'));
    await settle(tester);
    expect(find.text('Kept Backups'), findsOneWidget);
    expect(find.textContaining('4.0 KB'), findsOneWidget);
    // The server's own time zone, and this device's time where it differs.
    expect(find.text('Time (Europe/Berlin)'), findsOneWidget);
    // The time's row, and the schedule in the web's sentence.
    expect(find.textContaining('03:00 Europe/Berlin'), findsNWidgets(2));
    expect(find.textContaining('A backup every day at 03:00 Europe/Berlin'), findsOneWidget);
    expect(find.textContaining('Next: '), findsOneWidget);
    // Where they're kept, warned about inside the data folder, as the web.
    expect(find.textContaining('Kept in /data/backups, inside the data folder'), findsOneWidget);

    await tester.tap(find.text('Weekly'));
    await settle(tester);
    expect(fake.changes.last, (
      'PUT',
      '/api/backups/schedule',
      '{"schedule":"weekly"}',
    ));

    await tester.tap(find.text('Back Up Now'));
    await settle(tester);
    expect(fake.changes.last, ('POST', '/api/backups', '{}'));

    // Copies elsewhere: the token, shown once, in the command that fetches.
    await tester.ensureVisible(find.text('Make Token'));
    await tester.tap(find.text('Make Token'));
    await settle(tester);
    expect(fake.changes.last, ('POST', '/api/backups/token', '{}'));
    expect(find.text('Token for Copies Elsewhere'), findsOneWidget);
    expect(find.textContaining('Authorization: Bearer pbk_0123abcd'), findsOneWidget);
    expect(find.textContaining('/api/backups/pull'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await settle(tester);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await settle(tester);
    await tester.tap(find.text('Restore').last);
    await settle(tester);
    expect(find.text('Restore This Backup?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
    await settle(tester);
    expect(fake.changes.last, (
      'POST',
      '/api/backups/periscope-20261002-030000.db.gz/restore',
      '{}',
    ));
  });

  testWidgets('a backup downloads locked with a passphrase typed twice', (
    tester,
  ) async {
    // The save dialog, canceled; its temporary copy in a folder of its own.
    final temp = Directory.systemTemp.createTempSync('periscope-save');
    addTearDown(() => temp.deleteSync(recursive: true));
    for (final (channel, answer) in <(String, Object?)>[
      ('plugins.flutter.io/path_provider', temp.path),
      ('plugins.flutter.io/file_selector', null),
    ]) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        MethodChannel(channel),
        (call) async => answer,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(channel), null),
      );
    }
    final fake = await open(tester, const ServerAdminScreen());
    await tester.tap(find.text('Server Backups'));
    await settle(tester);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await settle(tester);
    await tester.tap(find.text('Download').last);
    await settle(tester);
    expect(find.text('Download Backup'), findsOneWidget);
    final download = find.widgetWithText(FilledButton, 'Download');
    // Too short for a file holding every password hash, even typed twice.
    await tester.enterText(fieldNamed('Passphrase (Optional)'), 'tröt horse');
    await settle(tester);
    await tester.enterText(fieldNamed('Passphrase Again'), 'tröt horse');
    await settle(tester);
    expect(find.textContaining('At least 12 characters'), findsOneWidget);
    expect(tester.widget<FilledButton>(download).onPressed, isNull);
    await tester.enterText(fieldNamed('Passphrase (Optional)'), 'tröt horse battery');
    await settle(tester);
    await tester.enterText(fieldNamed('Passphrase Again'), 'trot horse battery');
    await settle(tester);
    // Not until both match.
    expect(find.text("The passphrases don't match."), findsOneWidget);
    expect(tester.widget<FilledButton>(download).onPressed, isNull);
    await tester.enterText(fieldNamed('Passphrase Again'), 'tröt horse battery');
    await settle(tester);
    await tester.tap(download);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    expect(fake.changes.last, (
      'POST',
      '/api/backups/periscope-20261002-030000.db.gz/download',
      '{"passphrase":"tröt horse battery"}',
    ));
  });

  testWidgets('a locked backup to restore asks for its passphrase, and again when it is wrong', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('periscope-locked');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/backup.db.gz.age')..writeAsStringSync('age-encryption.org/v1');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/file_selector'),
      (call) async => call.method == 'openFile' ? <String>[file.path] : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/file_selector'), null),
    );
    // Real file reads and replies: pumped until [what] shows (or goes).
    Future<void> until(Finder what, {bool gone = false}) async {
      for (var i = 0; i < 40 && what.evaluate().isEmpty != gone; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await settle(tester);
    }

    final fake = await open(tester, const ServerAdminScreen());
    await tester.tap(find.text('Server Backups'));
    await settle(tester);
    await tester.tap(find.text('Restore from File'));
    await until(find.text('Restore from This File?'));
    await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
    await until(find.text('Locked Backup'));
    expect(find.text('Locked Backup'), findsOneWidget);
    final restore = find.widgetWithText(FilledButton, 'Restore');
    // Nothing to send until something's typed.
    expect(tester.widget<FilledButton>(restore).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'wrong');
    await settle(tester);
    await tester.tap(restore);
    await until(find.text("That passphrase doesn't open this backup."));
    expect(find.text("That passphrase doesn't open this backup."), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'right');
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
    await until(find.text('Locked Backup'), gone: true);
    expect(fake.changes.where((c) => c.$2 == '/api/backups/upload-restore').length, 3);
  });

  testWidgets('activity words entries as the web console does', (tester) async {
    await open(tester, const _Launcher());
    await tester.tap(find.text('Activity'));
    await settle(tester);
    expect(
      find.text('Jay woke Laptop, through a computer on its network'),
      findsOneWidget,
    );
    // Twice in a row, one row with a count, from its first time to its last.
    expect(find.text('Wrong password for “root”, 2 times'), findsOneWidget);
    expect(find.textContaining(' to '), findsWidgets);
    // Under its day, not a date on every row.
    expect(find.textContaining('2026'), findsNothing);
    expect(
      find.text('Jay turned on detailed logging on Desk, until turned off'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Upgrading Desk to full access failed: nobody approved it at the computer',
      ),
      findsOneWidget,
    );
    // One column, top to bottom; extras at the row's end in one order:
    // where from, then the time (the web's).
    final groups = find.byType(SettingsGroup);
    final lefts = {
      for (final e in groups.evaluate())
        tester.getTopLeft(find.byWidget(e.widget)).dx,
    };
    expect(lefts, hasLength(1));
    expect(
      tester.getTopLeft(find.text('from 203.0.113.4')).dx,
      lessThan(
        tester.getTopLeft(find.textContaining(RegExp('[AP]M to '))).dx,
      ),
    );
  });

  testWidgets('detailed logging: for an hour or kept on, from its page', (
    tester,
  ) async {
    final fake = await open(tester, const _Launcher());
    await tester.tap(find.text('Desk Page'));
    await settle(tester);
    final keep = find.text('Keep On');
    await tester.scrollUntilVisible(
      keep,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Off'), findsWidgets);
    expect(find.text('For an Hour'), findsOneWidget);
    await tester.tap(keep);
    await settle(tester);
    expect(fake.changes.last, (
      'POST',
      '/api/devices/1/diagnostics',
      '{"on":true,"keep":true}',
    ));
    // Desk runs Linux: its journal keeps the size in check.
    expect(
      find.text('On until turned off. The system journal limits its size.'),
      findsOneWidget,
    );
    await tester.tap(find.text('For an Hour'));
    await settle(tester);
    expect(fake.changes.last, (
      'POST',
      '/api/devices/1/diagnostics',
      '{"on":true,"keep":false}',
    ));
  });

  testWidgets('the agent logs are listed, and one opens in a viewer', (
    tester,
  ) async {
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
    await open(tester, const _Launcher());
    await tester.tap(find.text('Desk Page'));
    await settle(tester);
    final get = find.text('Get Logs');
    await tester.scrollUntilVisible(
      get,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('Its logs, one for each session, to read, copy or save.'),
      findsOneWidget,
    );
    await tester.tap(get);
    await settle(tester);
    expect(find.text('Agent Logs'), findsOneWidget);
    expect(find.text('Between Sessions'), findsOneWidget);
    await tester.tap(find.text('Session with Pixel'));
    await settle(tester);
    expect(find.text('Session with Pixel'), findsOneWidget);
    // The lines laid out in the log's list.
    String shown() => tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data)
        .join('\n');
    expect(shown(), contains('connected to http://srv'));
    expect(find.text('3 lines'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'pixel');
    // Filtered once typing pauses.
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('1 line'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(
      copied,
      '2026-10-03T14:06:00 agent: Pixel connecting through the server\n',
    );
    expect(find.text('Copied.'), findsOneWidget);
  });

  testWidgets('server settings: policy, email and providers shown', (
    tester,
  ) async {
    final fake = await open(tester, const ServerAdminScreen());
    // Its sections, as the web console's tabs, each a page further in.
    for (final name in <String>[
      'General',
      'Sign-In',
      'Notifications',
      'Features',
      'Connection',
      'Server Backups',
      'Diagnostics',
    ]) {
      expect(find.text(name), findsOneWidget);
    }
    Future<void> section(String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    // Each section page's back link, above its title.
    Future<void> back() async {
      await tester.tap(
      find.descendant(of: find.byType(BackLink), matching: find.byType(Text)),
    );
      await tester.pumpAndSettle();
    }

    await section('General');
    expect(find.text('Periscope'), findsOneWidget);
    await back();
    await section('Sign-In');
    expect(find.text('Dex'), findsOneWidget);
    await tester.tap(find.text('Strong'));
    await settle(tester);
    expect(fake.changes.last, (
      'PUT',
      '/api/settings',
      '{"password_policy":"strong"}',
    ));
    await back();
    await section('Notifications');
    expect(find.textContaining('noreply@example.com'), findsOneWidget);
    expect(find.text('…ab12cd'), findsOneWidget);
    await back();
    // The web terminal is switched on here as on the web console.
    await section('Features');
    await tester.tap(find.text('Web Terminal and Remote Desktops'));
    await settle(tester);
    expect(fake.changes.last, (
      'PUT',
      '/api/settings',
      '{"web_terminal":true}',
    ));
  });

  testWidgets('Features: Record Sessions after Run Command, as the web\'s', (tester) async {
    final fake = await open(tester, const ServerAdminScreen(), size: const Size(1400, 1800));
    await tester.tap(find.text('Features'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Record Sessions')).dy,
      greaterThan(tester.getTopLeft(find.text('Run Command')).dy),
    );
    // Off: no limits, no Recordings.
    expect(find.text('Keep For'), findsNothing);
    expect(find.text('Recordings'), findsNothing);
    await tester.tap(find.text('Record Sessions'));
    await settle(tester);
    expect(fake.changes.last, ('PUT', '/api/settings', '{"record_sessions":true}'));
  });

  testWidgets('Features: with Record Sessions on, Keep For and Most Space '
      'saved together, what they take, and Recordings', (tester) async {
    final fake = await open(
      tester,
      const ServerAdminScreen(),
      size: const Size(1400, 1800),
      before: (f) => f.recordSessions = true,
    );
    await tester.tap(find.text('Features'));
    await tester.pumpAndSettle();
    expect(find.text('Keep For'), findsOneWidget);
    expect(find.text('Days'), findsOneWidget);
    expect(find.text('Most Space'), findsOneWidget);
    expect(find.text('GB'), findsOneWidget);
    expect(find.text('Recordings take 1.5 MB of 100 GB, in /data/recordings.'), findsOneWidget);
    expect(find.text('Recordings'), findsOneWidget);
    // Out of range: put back, nothing sent.
    final sent = fake.changes.length;
    await tester.enterText(find.byKey(const ValueKey<String>('recordings-days')), '0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(fake.changes.length, sent);
    expect(find.text('30'), findsOneWidget);
    // Changed: saved, both together, as the web's.
    await tester.enterText(find.byKey(const ValueKey<String>('recordings-days')), '14');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(fake.changes.last, ('PUT', '/api/settings', '{"recordings_keep_days":14,"recordings_most_gb":100}'));
  });

  testWidgets('Alerts says who email goes to, and Send Test waits for a '
      'webhook or email, as the web\'s', (tester) async {
    // A wide page: tabs across the top, each form in its card.
    final fake = await open(
      tester,
      const ServerAdminScreen(),
      size: const Size(1400, 1600),
    );
    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();
    // Alerts cover backups and the disk too, both sides saying so.
    expect(find.textContaining('when backups fail or are overdue'), findsOneWidget);
    // The format is a dropdown, as the web's.
    expect(find.byType(PsSelect<String>), findsOneWidget);
    final test = find.text('Send Test').last;
    await tester.ensureVisible(test);
    expect(find.text('Set up Email first.'), findsOneWidget);
    await tester.tap(test);
    await settle(tester);
    // What's in the form is saved first, then tried.
    final hits = fake.changes.map((c) => c.$2).toList();
    expect(hits.indexOf('/api/alerts'), lessThan(hits.indexOf('/api/alerts/test')));
    expect(fake.changes.where((c) => c.$2 == '/api/alerts/test'), hasLength(1));
    expect(find.text('Test sent.'), findsOneWidget);
  });

  testWidgets('Alerts with nothing to send to: Send Test does nothing', (
    tester,
  ) async {
    final fake = await open(
      tester,
      const ServerAdminScreen(),
      size: const Size(1400, 1600),
      before: (f) => f.alerts = <String, Object?>{
        'webhook_set': false,
        'email_possible': true,
      },
    );
    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();
    final test = find.text('Send Test').last;
    await tester.ensureVisible(test);
    expect(find.text('Each admin with an address under Account.'), findsOneWidget);
    await tester.tap(test, warnIfMissed: false);
    await settle(tester);
    expect(fake.changes.where((c) => c.$2 == '/api/alerts/test'), isEmpty);
  });

  testWidgets('Server on a phone: a list of pages; Alerts is a row that '
      'opens its form, which saves and comes back', (tester) async {
    final fake = await open(tester, const ServerAdminScreen());
    // No tabs here: the sections are rows, and the intro says what it is.
    expect(find.text('Overview'), findsOneWidget);
    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();
    expect(find.byType(PsSelect<String>), findsNothing);
    await tester.tap(find.text('…ab12cd'));
    await tester.pumpAndSettle();
    expect(find.byType(PsSelect<String>), findsOneWidget);
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(fake.changes.last.$1, 'PUT');
    expect(fake.changes.last.$2, '/api/alerts');
    // Back on Notifications.
    expect(find.byType(PsSelect<String>), findsNothing);
    expect(find.text('…ab12cd'), findsOneWidget);
  });

  testWidgets('Server on a wide page: tabs across the top, landing on '
      'Overview; a line of it switches tab, and General saves in its card', (
    tester,
  ) async {
    final fake = await open(
      tester,
      const ServerAdminScreen(),
      size: const Size(1400, 1600),
    );
    expect(find.text('Version 0.1.0'), findsOneWidget);
    expect(find.text('Diagnostics'), findsOneWidget);
    await tester.tap(find.text('Offline Alerts'));
    await settle(tester);
    expect(find.byType(PsSelect<String>), findsOneWidget);
    expect(find.byType(BackLink), findsNothing);
    await tester.tap(find.text('General'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Home');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(fake.changes.last, ('PUT', '/api/settings', '{"name":"Home"}'));
  });

  testWidgets('Server Overview says what needs you first and opens where '
      "it's fixed", (tester) async {
    await open(tester, const ServerAdminScreen());
    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('2 things need you'), findsOneWidget);
    await tester.tap(find.text('Overview'));
    await settle(tester);
    expect(find.text('Version 0.1.0'), findsOneWidget);
    expect(find.text('1 of 2 computers online'), findsOneWidget);
    expect(find.text("1 computer has an out-of-date agent."), findsOneWidget);
    expect(find.text('Daily. None made yet.'), findsOneWidget);
    expect(find.text('40.0 GB free of 200 GB.'), findsOneWidget);
    // What needs you, first.
    final agents = tester.getTopLeft(find.text('Agents')).dy;
    final alerts = tester.getTopLeft(find.text('Offline Alerts')).dy;
    final email = tester.getTopLeft(find.text('Email')).dy;
    expect(agents < alerts && alerts < email, isTrue);
    // A line opens its section here, or its place.
    await tester.tap(find.text('Offline Alerts'));
    await settle(tester);
    expect(find.text('…ab12cd'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byType(BackLink), matching: find.byType(Text)),
    );
    await settle(tester);
    await tester.tap(find.text('Agents'));
    await settle(tester);
    expect(find.byType(DeployScreen), findsOneWidget);
  });

  testWidgets("a computer's response time, and Ping in a dialog", (
    tester,
  ) async {
    await open(tester, const ComputerScreen(1));
    expect(find.text('Response Time'), findsOneWidget);
    expect(find.text('31 ms'), findsOneWidget);
    await tester.ensureVisible(find.text('Ping'));
    await tester.tap(find.text('Ping'));
    await settle(tester);
    expect(find.text('Ping Desk'), findsOneWidget);
    expect(
      find.text('Lowest 21 ms, average 24 ms, highest 30 ms'),
      findsOneWidget,
    );
    expect(find.text('1 of 10 lost'), findsOneWidget);
  });

  testWidgets("a computer's Recordings, from its History's header, "
      'filtered to it, Back to it', (tester) async {
    final fake = await open(tester, const ComputerScreen(1));
    final button = find.widgetWithText(OutlinedButton, 'Recordings');
    await tester.ensureVisible(button);
    // In the History section's head, beside its title.
    expect(
      (tester.getCenter(button).dy - tester.getCenter(find.text('History')).dy).abs(),
      lessThan(24),
    );
    await tester.tap(button);
    await settle(tester);
    final asked = fake.requests.where((r) => r.url.path == '/api/recordings');
    expect(asked.last.url.queryParameters['device'], '1');
    expect(find.text('No recordings match these filters.'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(BackLink), matching: find.text('Desk')),
      findsOneWidget,
    );
  });

  testWidgets('an offline computer is checked from its network', (
    tester,
  ) async {
    await open(tester, const ComputerScreen(2));
    expect(find.text('Not connected'), findsOneWidget);
    await tester.ensureVisible(find.text('Check From the Network'));
    await tester.tap(find.text('Check From the Network'));
    await settle(tester);
    expect(find.text('Check Laptop From Its Network'), findsOneWidget);
    expect(find.text('Desk reached it at 192.0.2.6.'), findsOneWidget);
    expect(
      find.text('Lowest 1.0 ms, average 1.1 ms, highest 1.2 ms, 1 of 4 lost'),
      findsOneWidget,
    );
  });

  testWidgets('an asleep computer shared with you says who can wake it, '
      'instead of a Connect that is off for no reason', (tester) async {
    await open(
      tester,
      const ComputerScreen(2),
      role: 'member',
      before: (f) => f.laptopManage = false,
    );
    expect(find.text('Asleep. Jay or an admin can wake it.'), findsOneWidget);
    expect(find.text('Wake and Connect'), findsNothing);
  });

  testWidgets('without its owner\'s name, the line still reads', (
    tester,
  ) async {
    await open(
      tester,
      const ComputerScreen(2),
      role: 'member',
      before: (f) => f
        ..laptopManage = false
        ..laptopOwner = '',
    );
    expect(
      find.text('Asleep. Its owner or an admin can wake it.'),
      findsOneWidget,
    );
  });

  testWidgets('its owner gets Wake and Connect, and no such line', (
    tester,
  ) async {
    await open(tester, const ComputerScreen(2));
    expect(find.text('Asleep. Jay or an admin can wake it.'), findsNothing);
    expect(find.text('Wake and Connect'), findsOneWidget);
  });

  testWidgets("a health check that fails doesn't keep Server shut", (
    tester,
  ) async {
    await open(
      tester,
      const ServerAdminScreen(),
      failing: const <String>{'/api/health'},
    );
    expect(find.text('Overview'), findsNothing);
    expect(find.text('Sign-In'), findsOneWidget);
  });

  testWidgets('an older server without the Overview keeps About in General', (
    tester,
  ) async {
    await open(
      tester,
      const ServerAdminScreen(),
      missing: const <String>{'/api/health'},
    );
    expect(find.text('Overview'), findsNothing);
    await tester.tap(find.text('General'));
    await settle(tester);
    expect(find.text('0.1.0'), findsOneWidget);
  });

  testWidgets('one thing gone (a computer removed) says so, not that the '
      'server is old', (tester) async {
    await open(tester, const ComputerScreen(99));
    expect(find.textContaining('newer Periscope Server'), findsNothing);
    expect(find.textContaining('Not found'), findsOneWidget);
  });

  testWidgets('a page an older server lacks says so, with what to do', (
    tester,
  ) async {
    await open(
      tester,
      const BackupsScreen(),
      missing: const <String>{'/api/backups'},
    );
    expect(
      find.textContaining('needs a newer Periscope Server'),
      findsOneWidget,
    );
    expect(find.textContaining('Not found'), findsNothing);
  });

  testWidgets('sessions: who is connected, and ending one', (tester) async {
    final fake = await open(tester, const _Launcher());
    await tester.tap(find.text('Sessions'));
    await settle(tester);
    expect(find.text('Pixel'), findsOneWidget);
    expect(find.textContaining('on Desk'), findsOneWidget);
    await tester.tap(find.text('End Session'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'End Session'));
    await settle(tester);
    expect(fake.changes.last.$2, '/api/devices/1/disconnect');
  });

  testWidgets('sessions: a refresh that fails keeps the list, with a banner '
      'and Try Again, and End asks with how to stop them for good', (
    tester,
  ) async {
    final failing = <String>{};
    final fake = await open(tester, const _Launcher(), failing: failing);
    await tester.tap(find.text('Sessions'));
    await settle(tester);
    expect(find.text('Pixel'), findsOneWidget);
    failing.add('/api/sessions');
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.byType(LoadErrorBanner), findsOneWidget);
    expect(find.text('Pixel'), findsOneWidget);
    failing.clear();
    await tester.tap(
      find.descendant(
        of: find.byType(LoadErrorBanner),
        matching: find.text('Try Again'),
      ),
    );
    await settle(tester);
    expect(find.byType(LoadErrorBanner), findsNothing);
    await tester.tap(find.widgetWithText(OutlinedButton, 'End Session'));
    await tester.pumpAndSettle();
    expect(find.textContaining('To stop someone for good'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'End Session'));
    await settle(tester);
    expect(fake.changes.last.$2, '/api/devices/1/disconnect');
  });

  testWidgets('account shows what is set', (tester) async {
    await open(tester, const _Launcher());
    await tester.tap(find.text('Account'));
    await settle(tester);
    expect(find.text('Jay'), findsWidgets);
    expect(find.text('jay@example.com'), findsWidgets);
    expect(find.text('On. 7 recovery codes left.'), findsOneWidget);
    expect(find.text('Dex'), findsOneWidget);
  });

  testWidgets('account lists where it is signed in, and ends one or the others', (
    tester,
  ) async {
    final fake = await open(tester, const _Launcher());
    await tester.tap(find.text('Account'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('Unknown device'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Signed-In Devices'), findsOneWidget);
    expect(find.text('Periscope on Linux'), findsOneWidget);
    expect(find.text('Firefox on Windows'), findsOneWidget);
    expect(find.textContaining('from 203.0.113.7'), findsOneWidget);
    // This device has no End; the other two do.
    expect(find.widgetWithText(OutlinedButton, 'End'), findsNWidgets(2));
    await tester.tap(find.widgetWithText(OutlinedButton, 'End').first);
    await tester.pumpAndSettle();
    expect(find.text('End This Sign-In?'), findsOneWidget);
    expect(find.textContaining('Firefox on Windows is signed out'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'End'));
    await settle(tester);
    expect(fake.changes.last, ('DELETE', '/api/me/sessions/bbbb', ''));
    expect(find.text('Signed out Firefox on Windows.'), findsOneWidget);
    // This Device is a chip beside the name; End All Others is under the
    // list, as the web's section.
    expect(find.text('This Device'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('End All Others')).dy,
      greaterThan(tester.getTopLeft(find.text('Unknown device')).dy),
    );
    await tester.ensureVisible(find.text('End All Others'));
    await tester.tap(find.text('End All Others'));
    await tester.pumpAndSettle();
    expect(find.text('End All Other Sign-Ins?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'End All Others'));
    await settle(tester);
    expect(fake.changes.last, ('DELETE', '/api/me/sessions', ''));
  });

  for (final yes in <bool>[true, false]) {
    testWidgets('adding a sign-in method asks, naming both accounts, before '
        'it is added (${yes ? 'Add Account' : 'Cancel'})', (tester) async {
      final fake = await open(tester, const _Launcher());
      fake.ssoToAdd = true;
      final flow = SsoFlow.instance
        ..forceLink = true
        ..open = (uri) async {
          expect(uri.queryParameters['ticket'], 'tk');
          Future<void>.delayed(Duration.zero, () {
            SsoFlow.instance.deliver(
              Uri.parse('periscope://oidc-callback/?confirm=held'),
            );
          });
          return true;
        };
      addTearDown(() => flow.forceLink = null);
      await tester.tap(find.text('Account'));
      await settle(tester);
      await tester.scrollUntilVisible(
        find.text('Add Example ID'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Add Example ID'));
      await settle(tester);
      expect(find.text('Add Example ID Account?'), findsOneWidget);
      expect(
        find.text(
          'Add the Example ID account alice@example.com to the Periscope '
          'account Jay (jay)? Whoever signs in to alice@example.com can then '
          "sign in here as Jay. If you didn't just ask to add it, choose "
          'Cancel.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text(yes ? 'Add Account' : 'Cancel'));
      await settle(tester);
      final answer = fake.changes.last;
      expect((answer.$1, answer.$2), (
        yes ? 'POST' : 'DELETE',
        '/api/me/sso/confirm/held',
      ));
      if (yes) {
        // With the secret the app started with.
        expect(jsonDecode(answer.$3)['verifier'], hasLength(43));
        expect(find.text('Example ID added.'), findsOneWidget);
      } else {
        expect(find.text('Example ID added.'), findsNothing);
      }
    });
  }

  testWidgets('an account a provider made can set a password after signing '
      'in again (a phone: in a dialog)', (tester) async {
    final fake = await open(tester, const _Launcher(), phone: true);
    fake.noPassword = true;
    final flow = SsoFlow.instance
      ..forceLink = true
      ..open = (uri) async {
        expect(uri.queryParameters['reauth'], '1');
        expect(uri.queryParameters['ticket'], 'tk');
        expect(uri.queryParameters['challenge'], hasLength(43));
        Future<void>.delayed(Duration.zero, () {
          SsoFlow.instance.deliver(
            Uri.parse('periscope://oidc-callback/?code=again'),
          );
        });
        return true;
      }
      // Fresh only once the code is redeemed with the app's secret.
      ..confirm = (base, code, verifier) async {
        expect(code, 'again');
        fake.fresh = true;
      };
    addTearDown(() => flow.forceLink = null);
    await tester.tap(find.text('Account'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('Sign In Again with Dex'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Sign In Again with Dex'));
    await settle(tester);
    expect(find.text('Set a Password'), findsWidgets);
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2), reason: 'no current password asked');
    await tester.enterText(fields.at(0), 'a-long-enough-password-77');
    await tester.enterText(fields.at(1), 'a-long-enough-password-77');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Set Password'));
    await settle(tester);
    expect(
      fake.changes,
      contains((
        'POST',
        '/api/me/password/first',
        '{"password":"a-long-enough-password-77"}',
      )),
    );
    expect(find.text('Password set.'), findsOneWidget);
  });

  testWidgets('with password sign-in off, no password is offered', (
    tester,
  ) async {
    final fake = await open(tester, const _Launcher());
    fake
      ..noPassword = true
      ..passwordsOff = true;
    await tester.tap(find.text('Account'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.textContaining('Password sign-in is turned off on this server'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Sign In Again with Dex'), findsNothing);
    expect(find.text('Set a Password'), findsNothing);
  });

  testWidgets('two-step with no password: off without one, never on', (
    tester,
  ) async {
    final fake = await open(tester, const _Launcher());
    fake.noPassword = true;
    await tester.tap(find.text('Account'));
    await settle(tester);
    expect(find.text('Turn On'), findsNothing);
    expect(find.text('New Recovery Codes'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Turn Off'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Turn Off'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Turn off two-step verification? You sign in with a provider, so it "
        "isn't asked for.",
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      findsNothing,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Turn Off'));
    await settle(tester);
    expect(fake.changes.last, ('POST', '/api/me/two-step/off', '{}'));
  });

  testWidgets('a Signed-In Devices list that can\'t load says so there, '
      'with Try Again, and the rest of Account still opens', (tester) async {
    final fake = await open(
      tester,
      const _Launcher(),
      before: (f) => f.failing.add('/api/me/sessions'),
    );
    await tester.tap(find.text('Account'));
    await settle(tester);
    expect(find.text('jay@example.com'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Try Again'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Signed-In Devices'), findsOneWidget);
    expect(
      find.text("Couldn't load this: database is locked"),
      findsOneWidget,
    );
    fake.failing.clear();
    await tester.tap(find.text('Try Again'));
    await settle(tester);
    expect(find.text('Periscope on Linux'), findsOneWidget);
    expect(find.text('Try Again'), findsNothing);
  });

  Finder inDialog(Finder f) =>
      find.descendant(of: find.byType(AlertDialog), matching: f);
  // Account's Email row on a phone: its dialog, filled in and saved.
  Future<void> typeEmail(WidgetTester tester, String email) async {
    await tester.tap(find.text('Email'));
    await tester.pumpAndSettle();
    expect(find.text('Your Email'), findsOneWidget);
    await tester.enterText(inDialog(find.byType(TextField)), email);
    await tester.pump();
    await tester.tap(inDialog(find.widgetWithText(FilledButton, 'Save')));
    await tester.pumpAndSettle();
  }

  testWidgets('changing the email asks for the password; canceled, nothing '
      'is sent', (tester) async {
    final fake = await open(tester, const _Launcher(), phone: true);
    await tester.tap(find.text('Account'));
    await settle(tester);
    Iterable<(String, String, String?)> sent() =>
        fake.changes.where((c) => c.$2 == '/api/me/email');
    await typeEmail(tester, 'jay@example.org');
    expect(
      find.text('Enter your password to change your email address.'),
      findsOneWidget,
    );
    // Save waits for a password; Cancel sends nothing.
    expect(
      tester
          .widget<FilledButton>(inDialog(find.widgetWithText(FilledButton, 'Save')))
          .onPressed,
      isNull,
    );
    await tester.tap(inDialog(find.text('Cancel')));
    await settle(tester);
    expect(sent(), isEmpty);
    await typeEmail(tester, 'jay@example.org');
    await tester.enterText(inDialog(find.byType(TextField)), 'a stand-in password');
    await tester.pump();
    await tester.tap(inDialog(find.widgetWithText(FilledButton, 'Save')));
    await settle(tester);
    expect(sent().single, (
      'PUT',
      '/api/me/email',
      '{"email":"jay@example.org","password":"a stand-in password"}',
    ));
  });

  testWidgets('an account with no password sends the new email alone (the '
      'server wants a fresh sign-in)', (tester) async {
    final fake = await open(tester, const _Launcher(), phone: true);
    fake.noPassword = true;
    await tester.tap(find.text('Account'));
    await settle(tester);
    await typeEmail(tester, 'jay@example.net');
    await settle(tester);
    expect(
      find.text('Enter your password to change your email address.'),
      findsNothing,
    );
    expect(
      fake.changes.where((c) => c.$2 == '/api/me/email').single,
      ('PUT', '/api/me/email', '{"email":"jay@example.net"}'),
    );
  });

  testWidgets('email and sign-in methods are one group, as the web\'s card', (
    tester,
  ) async {
    await open(tester, const _Launcher(), phone: true);
    await tester.tap(find.text('Account'));
    await settle(tester);
    expect(find.text('Email and Sign-In Methods'), findsOneWidget);
    expect(find.text('Sign-In Methods'), findsNothing);
    expect(
      find.text(
        'Used to reset a forgotten password and to match you to a single '
        'sign-on account.',
      ),
      findsOneWidget,
    );
    // The email, then the providers, in that one group.
    final group = find.ancestor(
      of: find.text('Email and Sign-In Methods'),
      matching: find.byType(SettingsGroup),
    );
    expect(
      find.descendant(of: group, matching: find.text('Email')),
      findsOneWidget,
    );
    expect(find.descendant(of: group, matching: find.text('Dex')), findsOneWidget);
    expect(find.descendant(of: group, matching: find.text('Name')), findsNothing);
  });

  testWidgets('account on a wide window: your role beside your name, and '
      'name and email as fields with Save in their cards', (tester) async {
    final fake = await open(tester, const _Launcher());
    await tester.tap(find.text('Account'));
    await settle(tester);
    expect(find.text('Admin'), findsWidgets);
    expect(find.text('jay on Home Lab'), findsOneWidget);
    expect(find.text('Your Name'), findsOneWidget);
    expect(find.text('Email Address'), findsOneWidget);
    // Nothing changed, nothing to save.
    FilledButton save(int i) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save').at(i));
    expect(save(0).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Jay'), 'Jodie');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save').first);
    await settle(tester);
    expect(fake.changes, contains(('PUT', '/api/me/name', '{"name":"Jodie"}')));
    await tester.enterText(
      find.widgetWithText(TextField, 'jay@example.com'),
      'jay@example.org',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
    await settle(tester);
    // Nothing goes before the password is given (as the web's card asks).
    expect(fake.changes.where((c) => c.$2 == '/api/me/email'), isEmpty);
    expect(
      find.text('Enter your password to change your email address.'),
      findsOneWidget,
    );
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'a stand-in password',
    );
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await settle(tester);
    expect(
      fake.changes,
      contains((
        'PUT',
        '/api/me/email',
        '{"email":"jay@example.org","password":"a stand-in password"}',
      )),
    );
    // In the web's order: who you are, Sign-In, Signed-In Devices, Your Data.
    double y(String text) => tester.getTopLeft(find.text(text).first).dy;
    expect(y('Sign-In'), lessThan(y('Password')));
    expect(y('Password'), lessThan(y('Two-Step Verification')));
    await tester.scrollUntilVisible(
      find.text('Your Data'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(y('Signed-In Devices'), lessThan(y('Your Data')));
    expect(y('Your Data'), lessThan(y('Wake Routers')));
  });

  testWidgets('account on a wide window: a reload keeps a name being typed',
      (tester) async {
    await open(tester, const _Launcher());
    await tester.tap(find.text('Account'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Jay'), 'Jo');
    await tester.pump();
    // Something else on the page reloads it (Try Again, another save).
    final state = tester.state(find.byType(AccountScreen)) as dynamic;
    await tester.runAsync(() => state.reload() as Future<void>);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Jo'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Jay'), findsNothing);
    // The email, not touched, takes what the server says.
    expect(find.widgetWithText(TextField, 'jay@example.com'), findsOneWidget);
  });

  testWidgets('account closed while it loads leaves its fields be', (
    tester,
  ) async {
    await open(tester, const AccountScreen());
    final state = tester.state(find.byType(AccountScreen)) as dynamic;
    final loading = tester.runAsync(() => state.fetch() as Future<Object?>);
    await tester.pumpWidget(const SizedBox());
    Object? failed;
    try {
      await loading;
    } on Object catch (e) {
      failed = e;
    }
    expect(failed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('account on a phone: rows that open an editor, the name '
      'explained under it', (tester) async {
    await open(tester, const _Launcher(), phone: true);
    await tester.tap(find.text('Account'));
    await settle(tester);
    expect(find.text('Your Name'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(
      find.textContaining('How you show up to others here'),
      findsOneWidget,
    );
    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Jay'), findsOneWidget);
  });

  testWidgets('Signed-In Devices shows this device and the most recent few, '
      'then Show All', (tester) async {
    await open(tester, const _Launcher(), before: (f) => f.manySessions = true);
    await tester.tap(find.text('Account'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('Show All (9)'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    // This device, then by last use: one never used comes last.
    expect(find.text('Chrome on macOS'), findsNWidgets(3));
    expect(find.text('Unknown device'), findsNothing);
    await tester.tap(find.text('Show All (9)'));
    await settle(tester);
    expect(find.text('Chrome on macOS'), findsNWidgets(6));
    expect(find.text('Unknown device'), findsOneWidget);
    expect(find.text('Show All (9)'), findsNothing);
  });

  for (final b in Brightness.values) {
    testWidgets('Pure Black is offered only while the theme is dark '
        '(${b.name})', (tester) async {
      await open(tester, const SettingsScreen(), brightness: b);
      final row = find.ancestor(
        of: find.text('Pure Black'),
        matching: find.byType(SettingsSwitch),
      );
      expect(row, findsOneWidget);
      expect(
        tester.widget<SettingsSwitch>(row).onChanged,
        b == Brightness.dark ? isNotNull : isNull,
      );
    });
  }

  testWidgets('account on a server from before Signed-In Devices leaves it out', (
    tester,
  ) async {
    await open(
      tester,
      const _Launcher(),
      missing: const <String>{'/api/me/sessions'},
    );
    await tester.tap(find.text('Account'));
    await settle(tester);
    expect(find.text('Jay'), findsWidgets);
    expect(find.text('Signed-In Devices'), findsNothing);
  });
}

/// The server's screens, one tap away each, as the app's places are.
class _Launcher extends StatelessWidget {
  const _Launcher();

  @override
  Widget build(BuildContext context) {
    Widget go(String label, Widget screen) => TextButton(
      onPressed: () =>
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => screen)),
      child: Text(label),
    );
    return Scaffold(
      body: Column(
        children: <Widget>[
          go('Account', const AccountScreen()),
          go('Desk Page', const ComputerScreen(1)),
          go('People', const PeopleScreen()),
          go('Deploy', const DeployScreen()),
          go('Activity', const ActivityScreen()),
          go('Sessions', SessionsOverview(active: true, onShowHosts: () {})),
        ],
      ),
    );
  }
}

/// Turns its child's tickers off and on, as a hidden place has them.
class _TickerSwitch extends StatefulWidget {
  const _TickerSwitch({required this.child});
  final Widget child;

  @override
  State<_TickerSwitch> createState() => _TickerSwitchState();
}

class _TickerSwitchState extends State<_TickerSwitch> {
  bool _on = true;
  void set(bool on) => setState(() => _on = on);

  @override
  Widget build(BuildContext context) =>
      TickerMode(enabled: _on, child: widget.child);
}
