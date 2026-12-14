import 'features/server/periscope_server.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app_scope.dart';
import 'app/app_shell.dart';
import 'core/diagnostics.dart';
import 'core/platform/picture_in_picture.dart';
import 'core/platform/full_screen.dart';
import 'core/platform/mouse_capture.dart';
import 'core/platform/desktop_integration.dart';
import 'core/platform/keep_alive.dart';
import 'core/widgets/focus_ring.dart';
import 'core/widgets/window_frame.dart';
import 'core/platform/low_latency_network.dart';
import 'core/settings/settings_store.dart';
import 'core/theme/theme.dart';
import 'features/hosts/data/host_store.dart';
import 'features/hosts/data/reachability_probe.dart';
import 'features/keys/key_store.dart';
import 'features/backup/shared_hosts.dart';
import 'features/backup/sync_service.dart';
import 'features/terminal/snippets.dart';
import 'features/shortcuts/launcher_shortcuts.dart';
import 'features/lock/app_lock.dart';
import 'features/lock/lock_screen.dart';
import 'features/previews/preview_store.dart';
import 'features/sessions/session_manager.dart';
import 'features/tunnels/tunnel_manager.dart';
import 'features/vault/vault.dart';
import 'features/diagnostics/diagnostics_screen.dart';
import 'features/diagnostics/pipeline_test_screen.dart';
import 'features/hosts/model/host.dart';
import 'features/session/remote_session_screen.dart';
import 'features/updates/update_controller.dart';
import 'features/wake/wake_service.dart';
import 'l10n/l10n.dart';
import 'src/rust/api/diagnostics.dart' as rust_log;
import 'src/rust/frb_generated.dart';
import 'core/platform/hardware_keyboard_state.dart';
import 'features/hosts/ui/quick_connect.dart';
import 'core/widgets/adaptive.dart';
import 'features/settings/remote_access_settings.dart';

/// Routes everything worth keeping into [Diagnostics], which records only
/// while Diagnostic Logging is on: app logs, uncaught errors, and the Rust
/// core's lines (which also reach the console this way).
void _captureDiagnostics() {
  final print = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) Diagnostics.instance.add('app', message);
    print(message, wrapWidth: wrapWidth);
  };
  final priorOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    Diagnostics.instance.add('flutter', details.exceptionAsString());
    priorOnError?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    Diagnostics.instance.add('error', '$error\n$stack');
    return false;
  };
  rust_log.diagnosticLog().listen((line) {
    Diagnostics.instance.add('rust', line);
    print('rust: $line');
  });
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Started for a link (Linux and Windows pass it on the command line), or
  // handed one by a later launch while running.
  void link(Object? arg) {
    if (arg is String && linkTarget(arg) != null) {
      HostRequests.instance.add(HostRequestKind.link, arg);
    }
  }

  args.forEach(link);
  const MethodChannel('app.periscope/links').setMethodCallHandler((call) async {
    if (call.method == 'open') link(call.arguments);
  });
  LicenseRegistry.addLicense(_fontLicenses);
  LicenseRegistry.addLicense(_rustLicenses);
  LicenseRegistry.addLicense(_ffmpegLicense);

  // Brings up the Rust core. Everything protocol-related lives behind this,
  // so it has to succeed before the first screen builds.
  await RustLib.init();
  _captureDiagnostics();
  await FullScreen.instance.install();
  PictureInPicture.instance.install();
  unawaited(HardwareKeyboardState.instance.start());

  // An AppImage's taskbar icon on Wayland, and its launcher entry.
  unawaited(integrateAppImage());

  final hosts = HostStore();
  final settings = SettingsStore();
  final vault = Vault();
  final keys = KeyStore(vault: vault);
  final snippets = SnippetStore();
  await Future.wait(<Future<void>>[
    hosts.load(),
    settings.load(),
    keys.load(),
    snippets.load(),
  ]);
  // The diagnostic logs are kept on this device (the newest sessions, a
  // few MB at most), so a session that ended with the app can be copied.
  Diagnostics.instance.keepIn(
    Directory(
      '${(await getApplicationSupportDirectory()).path}'
      '${Platform.pathSeparator}logs',
    ),
  );
  applyDiagnosticLogging(settings.diagnosticLogging);

  final server = PeriscopeServer(settings: settings, vault: vault);
  unawaited(server.load());

  final shared = SharedHosts();
  final sync = SyncService(
    server: server,
    hosts: hosts,
    keys: keys,
    snippets: snippets,
    vault: vault,
    settings: settings,
    deviceName: 'Periscope on ${Platform.operatingSystem}',
    shared: shared,
  )..start();

  final updates = UpdateController(settings: settings, vault: vault);
  unawaited(updates.start());

  final sessions = SessionManager();
  // A diagnostic log for each session: from the first tab until a little
  // after the last one closes.
  sessions.addListener(
    () => Diagnostics.instance.sessionsOpen(
      sessions.sessions.map((s) => s.host.label).toList(),
    ),
  );
  final tunnels = TunnelManager();
  SessionKeepAlive(
    sessions: sessions,
    tunnels: tunnels,
    settings: settings,
  ).start();
  LowLatencyNetwork(sessions: sessions).start();

  LauncherShortcuts(hosts: hosts, settings: settings).start();

  // Settled before the first frame, so a locked app never shows unlocked.
  final lock = AppLock(settings: settings, vault: vault);
  await lock.start();

  /// A forgotten PIN's way out: everything Periscope keeps, gone.
  Future<void> eraseEverything() async {
    sessions.closeAll();
    await tunnels.stopEverything();
    await vault.eraseAll();
    final dir = await getApplicationSupportDirectory();
    if (dir.existsSync()) {
      for (final entry in dir.listSync()) {
        try {
          entry.deleteSync(recursive: true);
        } catch (_) {}
      }
    }
    await Future.wait(<Future<void>>[
      hosts.load(),
      settings.load(),
      keys.load(),
      snippets.load(),
    ]);
    await server.signOut();
  }

  // An update to the app may carry a newer agent than the one running.
  if (RemoteAccess.supported) unawaited(RemoteAccess.refreshIfOutdated());

  runApp(
    AppScope(
      hosts: hosts,
      settings: settings,
      vault: vault,
      probe: const ReachabilityProbe(),
      wake: const WakeService(),
      keys: keys,
      tunnels: tunnels,
      sessions: sessions,
      // A host this device has no picture of: the server's, from its web
      // desktop, for one shared with this person or, while its hosts are
      // kept in step with the web console, one of their own.
      previews: PreviewStore()
        ..fromServer = (id) async =>
            server.signedIn &&
                (id.startsWith(Host.sharedPrefix) ||
                    (settings.syncWeb &&
                        !id.startsWith(PeriscopeServer.hostPrefix) &&
                        !id.startsWith('quick:')))
            ? server.hostPicture(id)
            : null,
      updates: updates,
      lock: lock,
      snippets: snippets,
      server: server,
      sync: sync,
      shared: shared,
      child: PeriscopeApp(onErase: eraseEverything),
    ),
  );
}

class PeriscopeApp extends StatelessWidget {
  const PeriscopeApp({this.onErase, super.key});

  /// Erases everything, for the app lock's forgotten PIN.
  final Future<void> Function()? onErase;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final settings = scope.settings;
    final lock = scope.lock;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => MaterialApp(
        title: 'Periscope',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(
          Brightness.light,
          accent: settings.accent,
          compact: settings.compact,
        ),
        darkTheme: buildTheme(
          Brightness.dark,
          accent: settings.accent,
          amoled: settings.amoled,
          compact: settings.compact,
        ),
        themeMode: settings.themeMode,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // The user's text size and motion choices sit on top of the system's
        // rather than replacing them.
        builder: (context, child) {
          // Kept for code with no BuildContext; see l10n.dart.
          activeLocale = Localizations.localeOf(context);
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(
              textScaler: TextScaler.linear(
                mq.textScaler.scale(1) * settings.textScale,
              ),
              disableAnimations: mq.disableAnimations || settings.reduceMotion,
            ),
            // Toasts are said under these choices, so a snackbar keeps
            // still with Reduce Motion (MaterialApp's own messenger sits
            // above this builder and never sees it).
            child: ScaffoldMessenger(
              // Periscope's own title bar on computers, over everything,
              // the lock screen included.
              child: MouseCaptureShield(
                child: WindowFrame(
                  child: HingeAwareDialogs(
                    // Where the keyboard is, over everything.
                    child: FocusRing(
                      child: lock == null
                          ? child!
                          : LockGate(
                              lock: lock,
                              onErase: onErase ?? () async {},
                              child: child!,
                            ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        // PERISCOPE_PIPELINE_TEST=1 boots straight into the frame benchmark,
        // so throughput can be measured from a script without driving the UI.
        home: _startupScreen(),
      ),
    );
  }
}

/// Chooses the first screen.
///
/// The two environment overrides exist so the frame pipeline and a real VNC
/// connection can both be exercised from a script, which is the only way to
/// verify them without a human driving the UI.
Widget _startupScreen() {
  // Test scaffolding only: a release build ignores these, so nothing in the
  // environment can open a session that skips the certificate question.
  if (kReleaseMode) return const AppShell();
  final env = Platform.environment;
  if (env['PERISCOPE_PIPELINE_TEST'] == '1') return const PipelineTestScreen();

  for (final entry in <(String, Protocol, int)>[
    ('PERISCOPE_VNC_TEST', Protocol.vnc, 5900),
    ('PERISCOPE_RDP_TEST', Protocol.rdp, 3389),
  ]) {
    final (key, protocol, fallbackPort) = entry;
    final target = env[key];
    if (target == null || target.isEmpty) continue;
    final parts = target.split(':');
    return RemoteSessionScreen(
      host: Host(
        id: '${protocol.name}-test',
        label: '${protocol.label} Test',
        address: parts.first,
        protocol: protocol,
        port: parts.length > 1
            ? int.tryParse(parts[1]) ?? fallbackPort
            : fallbackPort,
        username: env['PERISCOPE_TEST_USER'],
        authMode: switch (env['PERISCOPE_TEST_AUTH']) {
          'tls' => AuthMode.tlsOnly,
          'nla' => AuthMode.nla,
          _ => AuthMode.auto,
        },
      ),
      passwordOverride:
          env['PERISCOPE_TEST_PASSWORD'] ?? env['PERISCOPE_VNC_PASSWORD'] ?? '',
      // A scripted run has nobody to answer the certificate question. It
      // trusts only when told to, and prints what it trusted.
      autoTrustCertificate: env['PERISCOPE_TEST_TRUST_CERT'] == '1',
    );
  }

  return const AppShell();
}

/// The Rust crates' licenses, gathered by tool/rust_licenses.py, plus the
/// operating system logos' source.
Stream<LicenseEntry> _rustLicenses() async* {
  final data = await rootBundle.load('assets/licenses/rust.json.gz');
  final json = jsonDecode(
    utf8.decode(gzip.decode(data.buffer.asUint8List())),
  ) as Map<String, Object?>;
  for (final entry in (json['entries'] as List<Object?>).cast<Map>()) {
    yield LicenseEntryWithLineBreaks(<String>[
      for (final p in (entry['packages'] as List<Object?>).cast<String>())
        p.split(' ').first,
    ], entry['text'] as String);
  }
  yield const LicenseEntryWithLineBreaks(
    <String>['Simple Icons'],
    'Operating system logos from Simple Icons (https://simpleicons.org), '
    'released under CC0 1.0 Universal. The logos remain the trademarks of '
    'their owners and are shown only to say what a host runs.',
  );
}

/// The bundled fonts' licenses, for the license page.
Stream<LicenseEntry> _fontLicenses() async* {
  for (final (family, file) in <(String, String)>[
    ('Atkinson Hyperlegible', 'assets/fonts/AtkinsonHyperlegible-OFL.txt'),
    ('Phosphor Icons', 'assets/fonts/Phosphor-LICENSE.txt'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono-OFL.txt'),
  ]) {
    yield LicenseEntryWithLineBreaks(<String>[
      family,
    ], await rootBundle.loadString(file));
  }
}

/// FFmpeg, inside the desktop's hardware decoder library (periscope-hwdec):
/// LGPL 2.1 or later, built without its GPL parts.
Stream<LicenseEntry> _ffmpegLicense() async* {
  if (!Platform.isLinux && !Platform.isWindows) return;
  yield LicenseEntryWithLineBreaks(<String>[
    'FFmpeg',
  ], await rootBundle.loadString('assets/licenses/FFmpeg-LGPL-2.1.txt'));
}
