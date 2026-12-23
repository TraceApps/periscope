import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/updates/app_updates.dart';
import 'package:periscope/features/updates/update_controller.dart';
import 'package:periscope/features/vault/vault.dart';

Map<String, Object?> release(
  String tag, {
  bool prerelease = false,
  List<String> assets = const <String>['app-release.apk'],
}) => <String, Object?>{
  'tag_name': tag,
  'name': 'Periscope $tag',
  'body': '### Fixed\n- Something',
  'html_url': 'https://github.com/$releaseRepo/releases/tag/$tag',
  'prerelease': prerelease,
  'assets': <Object?>[
    for (final a in assets)
      <String, Object?>{
        'name': a,
        'browser_download_url': 'https://example.invalid/$a',
        'url': 'https://api.github.com/assets/$a',
        'size': 100,
      },
  ],
};

class _MemoryVault extends Vault {
  final Map<String, String> _secrets = <String, String>{};

  @override
  Future<String?> secret(String name) async => _secrets[name];

  @override
  Future<void> setSecret(String name, String? value) async {
    if (value == null) {
      _secrets.remove(name);
    } else {
      _secrets[name] = value;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('versions', () {
    test('dev builds count up, and the release outranks them', () {
      expect(compareSemver('1.0.0-dev02', '1.0.0-dev01'), greaterThan(0));
      expect(compareSemver('1.0.0-dev10', '1.0.0-dev09'), greaterThan(0));
      expect(compareSemver('1.0.0', '1.0.0-dev10'), greaterThan(0));
      expect(compareSemver('1.0.1-dev01', '1.0.0'), greaterThan(0));
      expect(compareSemver('v1.2.0', '1.2.0'), 0);
      expect(compareSemver('1.0.0+7', '1.0.0+3'), 0);
    });

    test('a preview follows the dev builds, and rc and the release follow it', () {
      // The order the 1.0 pre-releases are named for: dev < preview < rc.
      const order = <String>[
        '1.0.0-dev09',
        '1.0.0-dev25',
        '1.0.0-preview.1',
        '1.0.0-preview.2',
        '1.0.0-preview.10',
        '1.0.0-rc.1',
        '1.0.0-rc.2',
        '1.0.0',
        '1.0.1-dev01',
      ];
      for (var i = 0; i < order.length; i++) {
        for (var j = 0; j < order.length; j++) {
          expect(
            compareSemver(order[i], order[j]).sign,
            (i - j).sign,
            reason: '${order[i]} against ${order[j]}',
          );
        }
      }
      expect(compareSemver('v1.0.0-preview.1+1400', '1.0.0-preview.1'), 0);
      // Why it isn't "beta": fields compare as text, and b sorts before d,
      // so a dev build would never be offered it.
      expect(compareSemver('1.0.0-beta.1', '1.0.0-dev25'), lessThan(0));
    });
  });

  group('assets', () {
    GithubRelease with_(List<String> names) =>
        GithubRelease.fromJson(release('v1.0.0', assets: names));

    test('a phone takes its own split APK when there is one', () {
      final r = with_(<String>[
        'app-armeabi-v7a-release.apk',
        'app-arm64-v8a-release.apk',
        'app-release.apk',
      ]);
      expect(r.assetFor(Abi.androidArm64)!.name, 'app-arm64-v8a-release.apk');
      expect(r.assetFor(Abi.androidArm)!.name, 'app-armeabi-v7a-release.apk');
    });

    test('otherwise the universal APK', () {
      final r = with_(<String>['app-release.apk']);
      expect(r.assetFor(Abi.androidArm64)!.name, 'app-release.apk');
    });

    test('a release without desktop builds has nothing for a desktop', () {
      expect(with_(<String>['app-release.apk']).assetFor(Abi.linuxX64), isNull);
    });

    test('each desktop takes its own build', () {
      final r = with_(<String>[
        'app-release.apk',
        'Periscope-x86_64.AppImage',
        'Periscope-aarch64.AppImage',
        'Periscope-windows-x64.zip',
      ]);
      expect(r.assetFor(Abi.linuxX64)!.name, 'Periscope-x86_64.AppImage');
      expect(r.assetFor(Abi.linuxArm64)!.name, 'Periscope-aarch64.AppImage');
      expect(r.assetFor(Abi.windowsX64)!.name, 'Periscope-windows-x64.zip');
      expect(r.assetFor(Abi.androidArm64)!.name, 'app-release.apk');
    });
  });

  group('fetch', () {
    test('stable skips pre-releases; dev takes the newest of all', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode(<Object?>[
            release('v1.0.0-dev02', prerelease: true),
            release('v0.9.0'),
            release('dev-latest', prerelease: true),
            release('v1.0.0-dev10', prerelease: true),
          ]),
          200,
        ),
      );
      final stable = await fetchLatestRelease(
        includePrereleases: false,
        client: client,
      );
      final dev = await fetchLatestRelease(
        includePrereleases: true,
        client: client,
      );
      expect(stable!.version, '0.9.0');
      expect(dev!.version, '1.0.0-dev10');
    });

    test('the preview reaches the dev channel, not the stable one', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode(<Object?>[
            release('v1.0.0-preview.1', prerelease: true),
            release('v1.0.0-dev25', prerelease: true),
            release('v1.0.0-dev24', prerelease: true),
          ]),
          200,
        ),
      );
      final dev = await fetchLatestRelease(
        includePrereleases: true,
        client: client,
      );
      final stable = await fetchLatestRelease(
        includePrereleases: false,
        client: client,
      );
      expect(dev!.version, '1.0.0-preview.1');
      expect(stable, isNull, reason: 'no full release yet');
    });

    test('a public repository never asks for a token', () async {
      expect(repoPublic, isTrue);
      final client = MockClient((_) async => http.Response('{}', 404));
      await expectLater(
        fetchLatestRelease(includePrereleases: true, client: client),
        throwsA(
          isA<UpdateCheckException>().having(
            (e) => e.needsToken,
            'token',
            false,
          ),
        ),
      );
    });

    test('the token is sent when there is one', () async {
      String? auth;
      final client = MockClient((request) async {
        auth = request.headers['Authorization'];
        return http.Response('[]', 200);
      });
      await fetchLatestRelease(
        includePrereleases: true,
        token: 'abc',
        client: client,
      );
      expect(auth, 'Bearer abc');
    });
  });

  group('controller', () {
    late Directory dir;
    late SettingsStore settings;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('periscope_updates_');
      settings = SettingsStore(directoryOverride: dir);
      await settings.load();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    UpdateController controller(
      String current,
      List<String> seen, {
      String newest = 'v1.0.0-dev03',
      Vault? vault,
      List<String?>? tokens,
    }) => UpdateController(
      settings: settings,
      vault: vault ?? _MemoryVault(),
      versionOverride: current,
      fetch: ({required bool includePrereleases, String? token}) async {
        seen.add(includePrereleases ? 'dev' : 'stable');
        tokens?.add(token);
        return includePrereleases || !newest.contains('-')
            ? GithubRelease.fromJson(
                release(newest, prerelease: newest.contains('-')),
              )
            : null;
      },
    );

    test('offers a newer dev build on the dev channel', () async {
      await settings.setUpdateChannel(UpdateChannel.dev);
      final seen = <String>[];
      final c = controller('1.0.0-dev02', seen);
      await c.check();
      expect(seen, <String>['dev']);
      expect(c.updateAvailable, isTrue);
      expect(c.showBanner, isTrue);
      await c.dismissBanner();
      expect(c.showBanner, isFalse);
      expect(c.updateAvailable, isTrue, reason: 'the dot stays');
    });

    test('a dev build follows Dev until a channel is chosen', () async {
      final seen = <String>[];
      final c = controller('1.0.0-dev02', seen);
      expect(c.channel, UpdateChannel.dev);
      await c.check();
      expect(seen, <String>['dev']);
      expect(c.updateAvailable, isTrue, reason: 'a fresh dev install is offered the next dev build');

      await settings.setUpdateChannel(UpdateChannel.stable);
      expect(c.channel, UpdateChannel.stable, reason: 'choosing Stable sticks, though it was the default');
      await c.check();
      expect(seen, <String>['dev', 'stable']);

      final release = controller('1.0.0', <String>[]);
      await settings.setUpdateChannel(UpdateChannel.dev);
      expect(release.channel, UpdateChannel.dev);
    });

    test('a release build starts on Stable', () async {
      expect(controller('1.0.0', <String>[]).channel, UpdateChannel.stable);
    });

    test('a dev build is offered the preview; a release build is not', () async {
      final seen = <String>[];
      final dev = controller('1.0.0-dev25', seen, newest: 'v1.0.0-preview.1');
      await dev.check();
      expect(dev.updateAvailable, isTrue);
      expect(dev.latest!.version, '1.0.0-preview.1');

      await settings.setUpdateChannel(UpdateChannel.stable);
      await dev.check();
      expect(dev.updateAvailable, isFalse, reason: 'Stable waits for 1.0.0');
      expect(seen, <String>['dev', 'stable']);
    });

    test('a fresh preview install follows Dev, so the next one reaches it', () async {
      final seen = <String>[];
      final c = controller('1.0.0-preview.1', seen, newest: 'v1.0.0-preview.2');
      expect(c.channel, UpdateChannel.dev);
      await c.check();
      expect(c.updateAvailable, isTrue);
      expect(
        controller('1.0.0-preview.2', <String>[], newest: 'v1.0.0-preview.1')
            .channel,
        UpdateChannel.dev,
      );
      final older = controller('1.0.0-preview.2', <String>[], newest: 'v1.0.0-dev25');
      await older.check();
      expect(older.updateAvailable, isFalse, reason: 'a dev build is older');
    });

    test('a token kept from the private days is never sent, and is deleted', () async {
      final vault = _MemoryVault();
      await vault.setSecret(updateTokenSecret, 'expired');
      final tokens = <String?>[];
      final c = controller('1.0.0-dev25', <String>[], vault: vault, tokens: tokens);
      await c.check();
      expect(tokens, <String?>[null]);
      expect(await vault.secret(updateTokenSecret), isNull);
    });

    test('the same version is not an update', () async {
      final c = controller('1.0.0-dev03', <String>[]);
      await c.check();
      expect(c.updateAvailable, isFalse);
    });

    test('automatic checks follow the frequency', () async {
      final seen = <String>[];
      final c = controller('1.0.0-dev02', seen);

      await c.maybeAutoCheck(startup: true);
      expect(seen, hasLength(1), reason: 'every launch checks at startup');
      await c.maybeAutoCheck();
      expect(seen, hasLength(1), reason: 'and only then');

      await settings.setUpdateFrequency(UpdateFrequency.daily);
      await c.maybeAutoCheck();
      expect(seen, hasLength(1), reason: 'just checked; not due');
      await settings.setUpdateLastCheck(
        DateTime.now().subtract(const Duration(days: 2)).millisecondsSinceEpoch,
      );
      await c.maybeAutoCheck();
      expect(seen, hasLength(2));

      await settings.setUpdateAutoCheck(false);
      await c.maybeAutoCheck(startup: true);
      expect(seen, hasLength(2), reason: 'off means off');
    });
  });
}
