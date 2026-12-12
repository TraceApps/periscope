// A design-review harness, test code in all but location.
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:io';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/widgets/adaptive.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/discovery/network_scan.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/settings/remote_access_settings.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';

/// Renders screens with real fonts to PNGs for design review:
///   flutter test test_visual --update-goldens
/// Output lands in test_visual/shots/ (not committed).

Future<void> loadFonts() async {
  // Never the real network: every visual test calls this first.
  NetworkScanner.offline = true;
  // And whatever still tries is refused, and named (see [socketAttempts]).
  IOOverrides.global = _NoNetwork();
  // Nor this computer's own services: Settings > This Computer asks
  // systemd every 3 s, which never answers on the test's clock.
  RemoteAccess.systemctl = (args) async =>
      args.contains('is-enabled') ? 'disabled' : 'inactive';
  // What Find Hosts shows instead: one saved, one not.
  NetworkScanner.offlineFinds = () => <FoundHost>[
    FoundHost('192.0.2.10')
      ..services.add(const FoundService(Protocol.rdp, 33892)),
    FoundHost('192.0.2.11')
      ..name = 'nas'
      ..mac = 'aa:bb:cc:dd:ee:11'
      ..services.addAll(const <FoundService>[
        FoundService(Protocol.ssh, 22),
        FoundService(Protocol.vnc, 5900),
      ]),
  ];
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      loader.addFont(rootBundle.load(f));
    }
    await loader.load();
  }

  await family('Atkinson Hyperlegible Next', <String>[
    'assets/fonts/AtkinsonHyperlegibleNext-Regular.ttf',
    'assets/fonts/AtkinsonHyperlegibleNext-SemiBold.ttf',
    'assets/fonts/AtkinsonHyperlegibleNext-Bold.ttf',
  ]);
  await family('Atkinson Hyperlegible Mono', <String>[
    'assets/fonts/AtkinsonHyperlegibleMono-Regular.ttf',
    'assets/fonts/AtkinsonHyperlegibleMono-SemiBold.ttf',
  ]);
  await family('PhosphorRegular', <String>['assets/fonts/Phosphor.ttf']);
  await family('PhosphorFill', <String>['assets/fonts/Phosphor-Fill.ttf']);
  await family('JetBrains Mono', <String>[
    'assets/fonts/JetBrainsMono-Regular.ttf',
    'assets/fonts/JetBrainsMono-Medium.ttf',
    'assets/fonts/JetBrainsMono-SemiBold.ttf',
  ]);
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter';
  final icons = File(
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  final loader = FontLoader('MaterialIcons')
    ..addFont(
      Future<ByteData>.value(ByteData.sublistView(icons.readAsBytesSync())),
    );
  await loader.load();
}

/// Every connection a visual test tried to open: none should be (the
/// harness fakes the checks), and [shot] fails a test that tried.
final List<String> socketAttempts = <String>[];

/// Refuses every outgoing connection, as an unplugged cable would.
final class _NoNetwork extends IOOverrides {
  Future<Never> _refuse(Object? host, int port) {
    socketAttempts.add('$host:$port');
    return Future<Never>.error(
      SocketException('Visual tests never connect ($host:$port)'),
    );
  }

  @override
  Future<Socket> socketConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) => _refuse(host, port);

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
  }) => _refuse(host, port);
}

class FakeProbe extends ReachabilityProbe {
  const FakeProbe(this.states);

  final Map<String, Reachability> states;

  @override
  Future<Reachability> probe(Host host, {Host? via}) async =>
      states[host.label] ?? Reachability.unreachable;

  // Every way in answers from [states]: the real ones ping and knock.
  @override
  Future<Reachability> port(Host host) => probe(host);

  @override
  Future<Reachability> recheck(
    Host host,
    ProbeMemory memory, {
    Host? via,
  }) => probe(host);

  @override
  Future<Map<String, Reachability>> probeAll(
    Iterable<Host> hosts, {
    int concurrency = 8,
    ProbeMemory? memory,
    bool recheck = false,
  }) async => <String, Reachability>{
    for (final h in hosts) h.id: await probe(h),
  };
}

/// A realistic host list: the mix a home lab actually has.
Future<AppScope Function(Widget)> seededScope({
  bool empty = false,
  bool grouped = false,
}) async {
  FlutterSecureStorage.setMockInitialValues(<String, String>{});
  final dir = Directory.systemTemp.createTempSync('periscope-shots');
  final hosts = HostStore(directoryOverride: dir);
  final settings = SettingsStore(directoryOverride: dir);
  await hosts.load();
  await settings.load();
  if (!empty) {
    await hosts.add(
      label: 'Office Desktop',
      address: '192.0.2.10',
      protocol: Protocol.rdp,
      port: 33892,
      macAddress: '00:00:5e:00:53:14',
      authMode: AuthMode.tlsOnly,
      tags: const <String>['home', 'kde'],
    );
    await hosts.add(
      label: 'Mini PC',
      address: '192.0.2.4',
      protocol: Protocol.ssh,
      username: 'sam',
      tags: const <String>['server', 'docker'],
    );
    await hosts.add(
      label: 'Media Server',
      address: '192.0.2.3',
      protocol: Protocol.ssh,
      username: 'root',
      macAddress: 'aa:bb:cc:dd:ee:01',
      tags: const <String>['server'],
    );
    await hosts.add(
      label: 'Work Laptop',
      address: '198.51.100.7',
      protocol: Protocol.rdp,
      tags: const <String>['tailscale', 'work'],
    );
    await hosts.add(
      label: 'Raspberry Pi',
      address: '203.0.113.20',
      protocol: Protocol.vnc,
      tags: const <String>['lab'],
    );
  }
  if (grouped) {
    for (final (label, group) in <(String, String)>[
      ('Office Desktop', 'Home'),
      ('Mini PC', 'Home'),
      ('Media Server', 'Home'),
      ('Work Laptop', 'Work'),
    ]) {
      final h = hosts.hosts.firstWhere((h) => h.label == label);
      await hosts.update(h.copyWith(group: group));
    }
    await settings.setGroupCollapsed('Work', true);
  }
  final previews = PreviewStore(directoryOverride: dir);
  if (!empty) {
    // A made-up desktop, so previews can be judged.
    for (final (label, hue) in <(String, double)>[
      ('Office Desktop', 215),
      ('Raspberry Pi', 150),
    ]) {
      final host = hosts.hosts.firstWhere((h) => h.label == label);
      await previews.save(host.id, 320, 180, fakeDesktop(320, 180, hue));
    }
    final mini = hosts.hosts.firstWhere((h) => h.label == 'Mini PC');
    await previews.saveText(
      mini.id,
      "sam@home-server:~\$ docker ps --format 'table {{.Names}}\\t{{.Status}}'\n"
      'NAMES          STATUS\n'
      'jellyfin       Up 3 days\n'
      'romm           Up 3 days\n'
      'nutritrace     Up 2 days (healthy)\n'
      'sam@home-server:~\$ uptime\n'
      ' 16:42:07 up 12 days,  4:18,  1 user,  load average: 0.21, 0.30\n'
      'sam@home-server:~\$',
    );
  }
  final vault = Vault();
  final keys = KeyStore(vault: vault, directoryOverride: dir);
  await keys.load();
  // Signed out, as on a first launch: the app always has one.
  final server = PeriscopeServer(settings: settings, vault: vault);
  return (Widget child) => AppScope(
    hosts: hosts,
    settings: settings,
    vault: vault,
    probe: const FakeProbe(<String, Reachability>{
      'Office Desktop': Reachability.reachable,
      'Mini PC': Reachability.reachable,
      'Media Server': Reachability.sleeping,
      'Work Laptop': Reachability.unreachable,
      'Raspberry Pi': Reachability.reachable,
    }),
    wake: const WakeService(),
    keys: keys,
    tunnels: TunnelManager(),
    sessions: SessionManager(),
    previews: previews,
    server: server,
    child: child,
  );
}

enum Device {
  phone(Size(412, 892), 2.625),
  // A Pixel Fold's inner screen, unfolded.
  fold(Size(841, 701), 2.625),
  desktop(Size(1280, 800), 1.5),
  // A maximized window on a 1080p monitor, for layouts that should use the
  // room. Only the shots that care about it.
  wide(Size(1920, 1040), 1.0),
  // A 4K monitor at 100% scaling.
  uhd(Size(3840, 2100), 1.0);

  const Device(this.logical, this.dpr);

  final Size logical;
  final double dpr;

  /// Sizes [tester]'s view as this device, the fold with its hinge down
  /// the middle, so a layout that puts something on the crease shows it.
  void apply(WidgetTester tester) {
    tester.view.physicalSize = logical * dpr;
    tester.view.devicePixelRatio = dpr;
    tester.view.displayFeatures = <DisplayFeature>[
      if (this == fold)
        DisplayFeature(
          // In logical pixels, as dart:ui gives them.
          bounds: Rect.fromLTWH(logical.width / 2, 0, 0, logical.height),
          type: DisplayFeatureType.fold,
          state: DisplayFeatureState.postureFlat,
        ),
    ];
  }

  /// The usual three.
  static const List<Device> common = <Device>[phone, fold, desktop];
}

Future<void> shot(
  WidgetTester tester,
  String name,
  Widget screen, {
  required AppScope Function(Widget) scope,
  Device device = Device.phone,
  Brightness brightness = Brightness.dark,
  Future<void> Function(WidgetTester tester)? then,
}) async {
  device.apply(tester);
  addTearDown(tester.view.reset);
  socketAttempts.clear();
  addTearDown(
    () => expect(socketAttempts, isEmpty, reason: 'a real connection'),
  );
  await tester.pumpWidget(
    scope(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(brightness),
        // As the app does: dialogs keep off a foldable's crease.
        builder: (context, child) => HingeAwareDialogs(child: child!),
        home: screen,
      ),
    ),
  );
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
  if (then != null) {
    await then(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('shots/${name}_${device.name}_${brightness.name}.png'),
  );
}

/// A plausible desktop in RGBA: a gradient wallpaper, two windows and a
/// taskbar.
Uint8List fakeDesktop(int w, int h, double hue) {
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final t = (x + y) / (w + h);
      var color = HSLColor.fromAHSL(
        1,
        (hue + t * 60) % 360,
        0.55,
        0.22 + t * 0.2,
      ).toColor();
      final inWin1 = x > 30 && x < 190 && y > 24 && y < 130;
      final inWin2 = x > 150 && x < 290 && y > 60 && y < 150;
      if (inWin2) {
        color = y < 70 ? const Color(0xFF2B303B) : const Color(0xFFECEFF4);
        if (y > 78 &&
            y < 140 &&
            x > 160 &&
            (y ~/ 8).isEven &&
            x < 160 + (y * 7 % 110)) {
          color = const Color(0xFF9AA3B2);
        }
      } else if (inWin1) {
        color = y < 34 ? const Color(0xFF1E222A) : const Color(0xFF12151B);
        if (y > 40 &&
            y < 124 &&
            x > 38 &&
            (y ~/ 7).isEven &&
            x < 40 + (y * 13 % 120)) {
          color = const Color(0xFF45D6C6);
        }
      }
      if (y > h - 14) color = const Color(0xFF101318);
      final i = (y * w + x) * 4;
      out[i] = (color.r * 255).round();
      out[i + 1] = (color.g * 255).round();
      out[i + 2] = (color.b * 255).round();
      out[i + 3] = 255;
    }
  }
  return out;
}
