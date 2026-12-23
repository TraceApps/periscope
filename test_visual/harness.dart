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
      ..services.add(const FoundService(Protocol.rdp, 13391)),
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
      label: 'Office PC',
      address: '192.0.2.10',
      protocol: Protocol.rdp,
      port: 13391,
      macAddress: '00:00:5e:00:53:04',
      authMode: AuthMode.tlsOnly,
      tags: const <String>['home', 'windows'],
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
      ('Office PC', 'Home'),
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
      ('Office PC', 215),
      ('Raspberry Pi', 150),
    ]) {
      final host = hosts.hosts.firstWhere((h) => h.label == label);
      // 640 wide, as the app saves them.
      await previews.save(host.id, 640, 360, fakeDesktop(640, 360, hue));
    }
    final mini = hosts.hosts.firstWhere((h) => h.label == 'Mini PC');
    await previews.saveText(
      mini.id,
      "sam@home-server:~\$ docker ps --format 'table {{.Names}}\\t{{.Status}}'\n"
      'NAMES          STATUS\n'
      'nginx          Up 3 days\n'
      'postgres       Up 3 days\n'
      'grafana        Up 2 days (healthy)\n'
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
      'Office PC': Reachability.reachable,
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

/// A real desktop in RGBA, so pictures of sessions and previews look like
/// what people see: Windows 11 (hue 215, the RDP one) or KDE Plasma (any
/// other hue). Both were taken from throwaway test machines with nothing
/// personal on them, and are kept in test_visual/assets as zlib-packed
/// 1280x720 RGBA; smaller sizes are averaged down from that.
Uint8List fakeDesktop(int w, int h, double hue) {
  const sw = 1280, sh = 720;
  final name = hue == 215 ? 'windows' : 'linux';
  final src = _desktops[name] ??= Uint8List.fromList(
    zlib.decode(
      File('test_visual/assets/desktop_${name}_${sw}x$sh.rgba.z').readAsBytesSync(),
    ),
  );
  if (w == sw && h == sh) return Uint8List.fromList(src);
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    final y0 = y * sh ~/ h;
    final y1 = ((y + 1) * sh ~/ h).clamp(y0 + 1, sh);
    for (var x = 0; x < w; x++) {
      final x0 = x * sw ~/ w;
      final x1 = ((x + 1) * sw ~/ w).clamp(x0 + 1, sw);
      var r = 0, g = 0, b = 0;
      for (var sy = y0; sy < y1; sy++) {
        for (var sx = x0; sx < x1; sx++) {
          final j = (sy * sw + sx) * 4;
          r += src[j];
          g += src[j + 1];
          b += src[j + 2];
        }
      }
      final n = (y1 - y0) * (x1 - x0);
      final i = (y * w + x) * 4;
      out[i] = r ~/ n;
      out[i + 1] = g ~/ n;
      out[i + 2] = b ~/ n;
      out[i + 3] = 255;
    }
  }
  return out;
}

final _desktops = <String, Uint8List>{};
