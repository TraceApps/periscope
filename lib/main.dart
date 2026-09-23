import 'package:flutter/material.dart';

import 'app/app_scope.dart';
import 'app/app_shell.dart';
import 'core/settings/settings_store.dart';
import 'core/theme/theme.dart';
import 'features/hosts/data/host_store.dart';
import 'features/hosts/data/reachability_probe.dart';
import 'features/vault/vault.dart';
import 'features/wake/wake_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final hosts = HostStore();
  final settings = SettingsStore();
  await Future.wait(<Future<void>>[hosts.load(), settings.load()]);

  runApp(
    AppScope(
      hosts: hosts,
      settings: settings,
      vault: Vault(),
      probe: const ReachabilityProbe(),
      wake: const WakeService(),
      child: const PeriscopeApp(),
    ),
  );
}

class PeriscopeApp extends StatelessWidget {
  const PeriscopeApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => MaterialApp(
        title: 'Periscope',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: settings.themeMode,
        home: const AppShell(),
      ),
    );
  }
}
