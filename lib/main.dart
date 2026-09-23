import 'package:flutter/material.dart';

import 'app/app_scope.dart';
import 'core/theme/theme.dart';
import 'features/hosts/data/host_store.dart';
import 'features/hosts/data/reachability_probe.dart';
import 'features/hosts/ui/hosts_screen.dart';
import 'features/vault/vault.dart';
import 'features/wake/wake_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final hosts = HostStore();
  await hosts.load();

  runApp(
    AppScope(
      hosts: hosts,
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
    return MaterialApp(
      title: 'Periscope',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: const HostsScreen(),
    );
  }
}
