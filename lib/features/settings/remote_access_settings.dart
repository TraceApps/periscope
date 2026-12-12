import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import '../../core/widgets/spinner.dart';

/// Periscope's agent on this computer: letting the user's other devices
/// connect here. The agent comes inside the app (the AppImage carries it);
/// switching it on runs its `install`, which copies it out and runs it as a
/// user service that starts with every desktop session. Who may connect
/// (pairing, a password, one-time codes) is the agent's own settings page.
class RemoteAccess {
  const RemoteAccess._();

  /// Linux for now; Windows when its agent comes.
  static bool get supported => Platform.isLinux;

  static String get _home => Platform.environment['HOME'] ?? '';

  /// Where the running copy lives once installed.
  static String get installedPath => '$_home/.local/bin/periscope-agent';

  /// The agent that came with this app: inside the AppImage, or beside the
  /// app in a build of it.
  static String? get bundledPath {
    final appDir = Platform.environment['APPDIR'];
    final candidates = <String>[
      if (appDir != null) '$appDir/usr/bin/periscope-agent',
      '${File(Platform.resolvedExecutable).parent.path}/periscope-agent',
    ];
    return candidates.where((p) => File(p).existsSync()).firstOrNull;
  }

  /// Asks systemd (`systemctl --user ...`) for its answer. Tests answer
  /// instead: the visual harness has no agent installed.
  @visibleForTesting
  static Future<String> Function(List<String> args) systemctl = _systemctl;

  static Future<String> _systemctl(List<String> args) async {
    try {
      final r = await Process.run('systemctl', <String>['--user', ...args]);
      return '${r.stdout}'.trim();
    } catch (_) {
      return '';
    }
  }

  static Future<bool> enabled() async =>
      await systemctl(<String>['is-enabled', 'periscope-agent']) == 'enabled';

  static Future<bool> running() async =>
      await systemctl(<String>['is-active', 'periscope-agent']) == 'active';

  /// Switches it on (or updates it): an error message when that failed.
  static Future<String?> enable() async {
    final agent = bundledPath ?? installedPath;
    if (!File(agent).existsSync()) return 'noAgent';
    try {
      final r = await Process.run(agent, <String>['install']);
      return r.exitCode == 0 ? null : '${r.stderr}'.trim();
    } catch (e) {
      return '$e';
    }
  }

  static Future<String?> disable() async {
    final agent = File(installedPath).existsSync()
        ? installedPath
        : bundledPath;
    if (agent == null) return null;
    try {
      final r = await Process.run(agent, <String>['uninstall']);
      return r.exitCode == 0 ? null : '${r.stderr}'.trim();
    } catch (e) {
      return '$e';
    }
  }

  /// After the app updates, the agent it carries may be newer than the one
  /// running: this puts it in place (and restarts it), once, at start. Never
  /// over an agent joined to a Periscope Server (the server keeps it on its
  /// build, and putting this one back would undo each update), with the
  /// system service installed (that's the agent then), or over a copy put
  /// in place after the one carried here was built (an older app's).
  static Future<void> refreshIfOutdated() async {
    final bundled = bundledPath;
    if (!supported || bundled == null || !await enabled()) return;
    if (joinedToServer || File(systemUnit).existsSync()) return;
    final installed = File(installedPath);
    if (installed.existsSync()) {
      if (await _same(File(bundled), installed)) return;
      final newer = (await File(
        bundled,
      ).lastModified()).isAfter(await installed.lastModified());
      if (!newer) return;
    }
    await enable();
  }

  /// The agent's own settings folder (its crate::os::config_dir).
  static String get _configDir {
    final xdg = Platform.environment['XDG_CONFIG_HOME'];
    return '${xdg != null && xdg.isNotEmpty ? xdg : '$_home/.config'}'
        '/periscope-agent';
  }

  /// Joined to a Periscope Server, which updates it.
  static bool get joinedToServer =>
      File('$_configDir/server.json').existsSync();

  /// The Linux system service's unit (the agent's hostd.rs).
  static const String systemUnit =
      '/etc/systemd/system/periscope-agent-system.service';

  static Future<bool> _same(File a, File b) async {
    if (await a.length() != await b.length()) return false;
    final (x, y) = (await a.readAsBytes(), await b.readAsBytes());
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  static final Uri settingsPage = Uri.parse('http://127.0.0.1:8740/settings');
}

class RemoteAccessSettings extends StatefulWidget {
  const RemoteAccessSettings({super.key});

  @override
  State<RemoteAccessSettings> createState() => _RemoteAccessSettingsState();
}

class _RemoteAccessSettingsState extends State<RemoteAccessSettings> {
  bool? _enabled;
  bool _running = false;
  bool _busy = false;
  String? _error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // It can be quit from its tray icon, or started again at login.
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final (on, running) = (
      await RemoteAccess.enabled(),
      await RemoteAccess.running(),
    );
    if (mounted && !_busy) {
      setState(() {
        _enabled = on;
        _running = running;
      });
    }
  }

  /// What the switch was last asked to do, for Try Again to do again.
  bool? _wanted;

  Future<void> _set(bool on) async {
    _wanted = on;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = on
        ? await RemoteAccess.enable()
        : await RemoteAccess.disable();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final on = _enabled ?? false;
    final bundled =
        RemoteAccess.bundledPath != null ||
        File(RemoteAccess.installedPath).existsSync();
    // Still checking what the agent is doing, or in the middle of starting or
    // stopping it (seconds): a spinner instead of a switch that would flicker
    // off then on, or look idle while it works.
    final working = _busy || (_enabled == null && _error == null);
    return Column(
      children: <Widget>[
        SettingsGroup(
          children: <Widget>[
            if (working)
              SettingsRow(
                icon: PsIcons.broadcast,
                title: l.remoteAccessAllow,
                subtitle: l.remoteAccessAllowBody,
                trailing: const SizedBox(
                  width: 20,
                  height: 20,
                  child: PsSpinner(strokeWidth: 2),
                ),
              )
            else
              SettingsSwitch(
                icon: PsIcons.broadcast,
                title: l.remoteAccessAllow,
                subtitle: l.remoteAccessAllowBody,
                value: on,
                onChanged: bundled ? (v) => unawaited(_set(v)) : null,
              ),
            if (on && !working)
              SettingsRow(
                icon: _running ? PsIcons.checkCircle : PsIcons.pauseCircle,
                title: _running ? l.remoteAccessRunning : l.remoteAccessStopped,
                subtitle: _running
                    ? l.remoteAccessRunningBody
                    : l.remoteAccessStoppedBody,
              ),
            if (on && _running && !working)
              SettingsLink(
                icon: PsIcons.devices,
                title: l.remoteAccessManage,
                subtitle: l.remoteAccessManageBody,
                onTap: () => unawaited(
                  launchUrl(
                    RemoteAccess.settingsPage,
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
          ],
        ),
        if (!bundled || _error != null)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Tk.s4,
              vertical: Tk.s2,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  child: Text(
                    !bundled || _error == 'noAgent'
                        ? l.remoteAccessMissing
                        : l.remoteAccessFailed(_error!),
                    style: t.bodySmall?.copyWith(color: c.danger),
                  ),
                ),
                if (_error != null && bundled)
                  TextButton(
                    // Does again what failed, rather than only looking again.
                    onPressed: () {
                      final again = _wanted;
                      if (again != null) {
                        unawaited(_set(again));
                      } else {
                        setState(() => _error = null);
                        unawaited(_load());
                      }
                    },
                    child: Text(l.manageTryAgain),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
