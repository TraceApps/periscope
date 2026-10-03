import 'package:flutter/widgets.dart';

import '../core/settings/settings_store.dart';
import '../features/hosts/data/host_store.dart';
import '../features/hosts/data/reachability_probe.dart';
import '../features/keys/key_store.dart';
import '../features/lock/app_lock.dart';
import '../features/previews/preview_store.dart';
import '../features/sessions/session_manager.dart';
import '../features/tunnels/tunnel_manager.dart';
import '../features/updates/update_controller.dart';
import '../features/vault/vault.dart';
import '../features/wake/wake_service.dart';
import '../features/terminal/snippets.dart';
import '../features/backup/shared_hosts.dart';
import '../features/backup/sync_service.dart';
import '../features/server/periscope_server.dart';

/// Carries the app's services down the tree.
///
/// Deliberately plain Flutter rather than a state-management package. The
/// service graph is four objects wide and the only mutable one already exposes
/// [Listenable], so a container plus [ListenableBuilder] covers it without
/// adding a dependency or a code-generation step.
class AppScope extends InheritedWidget {
  const AppScope({
    required this.hosts,
    required this.settings,
    required this.vault,
    required this.probe,
    required this.wake,
    required this.keys,
    required this.tunnels,
    required this.sessions,
    required this.previews,
    required super.child,
    this.updates,
    this.lock,
    this.snippets,
    this.server,
    this.sync,
    this.shared,
    super.key,
  });

  final HostStore hosts;
  final SettingsStore settings;
  final Vault vault;
  final ReachabilityProbe probe;
  final WakeService wake;
  final KeyStore keys;
  final TunnelManager tunnels;
  final SessionManager sessions;
  final PreviewStore previews;

  /// Update checking; absent in tests and screenshots, which never need it.
  final UpdateController? updates;

  /// The app lock; absent in tests and screenshots.
  final AppLock? lock;

  /// Saved terminal commands; absent in tests and screenshots.
  final SnippetStore? snippets;

  /// The Periscope Server this device signs in to; absent in tests and
  /// screenshots.
  final PeriscopeServer? server;

  /// Keeps the connections in step with the server; absent in tests and
  /// screenshots.
  final SyncService? sync;

  /// The hosts others shared with this person on the server; absent in tests
  /// and screenshots unless given.
  final SharedHosts? shared;

  static AppScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'No AppScope above this widget');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      hosts != oldWidget.hosts ||
      settings != oldWidget.settings ||
      vault != oldWidget.vault ||
      probe != oldWidget.probe ||
      wake != oldWidget.wake ||
      keys != oldWidget.keys ||
      tunnels != oldWidget.tunnels ||
      sessions != oldWidget.sessions ||
      previews != oldWidget.previews ||
      updates != oldWidget.updates ||
      lock != oldWidget.lock ||
      snippets != oldWidget.snippets ||
      server != oldWidget.server ||
      sync != oldWidget.sync ||
      shared != oldWidget.shared;
}
