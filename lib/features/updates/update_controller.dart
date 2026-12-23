import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/settings/settings_store.dart';
import '../vault/vault.dart';
import 'app_installer.dart';
import 'app_updates.dart';

/// The token the updater signs in with, in the keychain.
const String updateTokenSecret = 'githubToken';

enum UpdateCheckState { idle, checking, done, failed }

/// Finds newer releases and installs them.
///
/// Checks on demand, and on its own as the settings say: every launch, or
/// daily or weekly. While the app is open it looks again every half hour so
/// a daily check still happens without a relaunch; that timer only runs
/// while the app is in front.
class UpdateController extends ChangeNotifier with WidgetsBindingObserver {
  UpdateController({
    required this.settings,
    required this.vault,
    @visibleForTesting this.fetch = fetchLatestRelease,
    @visibleForTesting String? versionOverride,
  }) : _currentVersion = versionOverride;

  final SettingsStore settings;
  final Vault vault;

  @visibleForTesting
  final Future<GithubRelease?> Function({
    required bool includePrereleases,
    String? token,
  })
  fetch;

  String? _currentVersion;
  String? _buildNumber;
  GithubRelease? _latest;
  UpdateCheckState _state = UpdateCheckState.idle;
  UpdateCheckException? _error;

  bool _installing = false;
  bool _staged = false;
  double _progress = 0;
  String? _installError;

  Timer? _timer;

  /// The version with its build number, e.g. `1.0.0-dev02 (66)`, which tells
  /// apart two builds published under the same version.
  String? get displayVersion {
    final v = _currentVersion;
    if (v == null) return null;
    final b = _buildNumber;
    return b == null || b.isEmpty ? v : '$v ($b)';
  }

  GithubRelease? get latest => _latest;
  UpdateCheckState get state => _state;
  UpdateCheckException? get error => _error;
  bool get installing => _installing;

  /// The Android update is already downloaded (the install screen was left
  /// and reopened, say), so installing only opens the installer again.
  bool get updateStaged => _staged;
  /// The update channel in effect: chosen, or by this build's kind.
  UpdateChannel get channel => settings.updateChannelFor(_currentVersion);

  double get progress => _progress;
  String? get installError => _installError;

  bool get updateAvailable {
    final latest = _latest;
    final current = _currentVersion;
    return latest != null &&
        current != null &&
        compareSemver(latest.version, current) > 0;
  }

  /// Reads the version, runs the startup check, and starts the half-hourly
  /// look while the app is in front.
  Future<void> start() async {
    if (_currentVersion == null) {
      final info = await PackageInfo.fromPlatform();
      _currentVersion = info.version;
      _buildNumber = info.buildNumber;
    }
    // A Windows update that couldn't go in says so (its helper ran after
    // this app had closed, and started this version again).
    _installError = await takeWindowsUpdateNote() ?? _installError;
    notifyListeners();
    unawaited(cleanUpdateArtifacts(_currentVersion!));
    WidgetsBinding.instance.addObserver(this);
    _resume();
    await maybeAutoCheck(startup: true);
  }

  void _resume() {
    _timer?.cancel();
    _timer = Timer.periodic(
      const Duration(minutes: 30),
      (_) => maybeAutoCheck(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resume();
      unawaited(maybeAutoCheck());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The automatic check, honoring the switch and the frequency. Safe to call
  /// often: it only reaches GitHub when a check is due.
  Future<void> maybeAutoCheck({bool startup = false}) async {
    if (!settings.updateAutoCheck) return;
    final due = switch (settings.updateFrequency) {
      UpdateFrequency.launch => startup,
      UpdateFrequency.daily => _elapsed >= const Duration(days: 1),
      UpdateFrequency.weekly => _elapsed >= const Duration(days: 7),
    };
    if (due) await check();
  }

  Duration get _elapsed => DateTime.now().difference(
    DateTime.fromMillisecondsSinceEpoch(settings.updateLastCheck),
  );

  Future<void> check() async {
    if (_state == UpdateCheckState.checking) return;
    _state = UpdateCheckState.checking;
    _error = null;
    notifyListeners();
    try {
      _latest = await fetch(
        includePrereleases: channel == UpdateChannel.dev,
        token: await _token(),
      );
      _state = UpdateCheckState.done;
      await _refreshStaged();
      await settings.setUpdateLastCheck(DateTime.now().millisecondsSinceEpoch);
    } on UpdateCheckException catch (e) {
      _error = e;
      _state = UpdateCheckState.failed;
    }
    notifyListeners();
  }

  Future<void> install() async {
    final asset = _latest?.platformAsset;
    if (asset == null || _installing) return;
    _installing = true;
    _progress = 0;
    _installError = null;
    notifyListeners();
    try {
      await downloadAndInstall(
        asset,
        version: _latest!.version,
        token: await _token(),
        onProgress: (p) {
          _progress = p;
          notifyListeners();
        },
      );
    } catch (e) {
      _installError = installFailureWords(e);
    }
    _installing = false;
    await _refreshStaged();
    notifyListeners();
  }

  /// The token to sign in to GitHub with: none once the repository is
  /// public, and one kept from the private days is deleted, since nothing
  /// uses it and its setting is gone.
  Future<String?> _token() async {
    if (!repoPublic) return vault.secret(updateTokenSecret);
    if (await vault.secret(updateTokenSecret) != null) {
      await vault.setSecret(updateTokenSecret, null);
    }
    return null;
  }

  Future<void> _refreshStaged() async {
    final latest = _latest;
    final asset = latest?.platformAsset;
    _staged =
        latest != null &&
        asset != null &&
        await isUpdateStaged(asset, latest.version);
  }

  Future<void> dismissBanner() async {
    final v = _latest?.version;
    if (v != null) await settings.setUpdateBannerDismissed(v);
    notifyListeners();
  }

  /// Whether the banner should show: an update, not yet dismissed.
  bool get showBanner =>
      updateAvailable && settings.updateBannerDismissed != _latest?.version;
}
