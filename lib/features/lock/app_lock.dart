import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';

import '../../core/settings/settings_store.dart';
import '../../src/rust/api/secrets.dart' as secrets;
import '../vault/vault.dart';

/// Hashes and checks PINs. Argon2id in the Rust core in the app; tests pass
/// something quicker.
abstract class PinHasher {
  const PinHasher();
  Future<String> hash(String pin);
  Future<bool> verify(String pin, String hash);
}

class Argon2PinHasher extends PinHasher {
  const Argon2PinHasher();
  @override
  Future<String> hash(String pin) => secrets.hashPin(pin: pin);
  @override
  Future<bool> verify(String pin, String hash) =>
      secrets.verifyPin(pin: pin, hash: hash);
}

/// Fingerprint or face unlock, through the platform.
abstract class Biometrics {
  const Biometrics();
  Future<bool> available();
  Future<bool> authenticate(String reason);
}

class PlatformBiometrics extends Biometrics {
  PlatformBiometrics();
  final LocalAuthentication _auth = LocalAuthentication();

  @override
  Future<bool> available() async {
    // local_auth has no Linux implementation.
    if (kIsWeb || Platform.isLinux) return false;
    try {
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: !Platform.isWindows,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }
}

/// Runs [action], a system picker or prompt that briefly covers the app,
/// without it counting as leaving the app; see [AppLock.hold].
Future<T> leavingBriefly<T>(Future<T> Function() action) =>
    AppLock.current?.hold(action) ?? action();

/// What checking a PIN came to. [unavailable]: the system keychain, which
/// keeps the PIN's hash, can't be read now; not counted as a wrong PIN.
enum PinResult { ok, wrong, waiting, unavailable }

/// The app lock: whether Periscope is locked now, and the rules for when it
/// locks and unlocks.
///
/// It locks at launch and when the app comes back after [LockAfter] in the
/// background. On a computer, where the window can stay open all day, it
/// also locks after [LockAfter] with no key or pointer input (a minute at
/// least, for Immediately). Wrong PINs earn a wait that doubles from the
/// fifth on, kept in settings so restarting the app does not clear it, and
/// counted on a clock that setting the system's time doesn't move. Open
/// sessions keep running behind the lock; it hides them, it does not end
/// them.
class AppLock extends ChangeNotifier with WidgetsBindingObserver {
  AppLock({
    required this.settings,
    required this.vault,
    PinHasher? hasher,
    Biometrics? biometrics,
    DateTime Function()? now,
    @visibleForTesting Duration Function()? uptime,
    @visibleForTesting bool? watchIdle,
    @visibleForTesting MethodChannel? privacyChannel,
  }) : hasher = hasher ?? const Argon2PinHasher(),
       biometrics = biometrics ?? PlatformBiometrics(),
       _now = now ?? DateTime.now,
       _uptime = uptime ?? _monotonic,
       _watchIdle =
           watchIdle ??
           (!kIsWeb &&
               (Platform.isLinux || Platform.isWindows || Platform.isMacOS)),
       _privacy =
           privacyChannel ?? const MethodChannel('app.periscope/privacy');

  final SettingsStore settings;
  final Vault vault;
  final PinHasher hasher;
  final Biometrics biometrics;
  final DateTime Function() _now;
  final MethodChannel _privacy;

  /// Time that only moves forward (not the wall clock): for idle time and
  /// for a wrong-PIN wait while the app runs.
  final Duration Function() _uptime;
  static final Stopwatch _since = Stopwatch()..start();
  static Duration _monotonic() => _since.elapsed;

  /// A computer: lock after time with no input, not only time away.
  final bool _watchIdle;
  Duration _lastInput = Duration.zero;
  Timer? _idleTimer;

  /// The shortest idle time that locks, whatever Lock After says.
  static const minIdle = Duration(minutes: 1);

  /// A wrong-PIN wait set while running: until when, on [_uptime].
  Duration? _waitEnds;

  static const _pinSecret = 'lockPin';

  /// The running app's lock, for [leavingBriefly].
  static AppLock? current;

  /// Wrong PINs allowed before the first wait.
  static const freeTries = 5;

  bool _locked = false;
  bool get locked => _locked;

  bool _biometricsAvailable = false;

  /// Whether this device can unlock with a fingerprint or face.
  bool get biometricsAvailable => _biometricsAvailable;

  /// Whether the lock screen should offer (and start with) biometrics.
  bool get useBiometrics => _biometricsAvailable && settings.lockBiometric;

  DateTime? _leftAt;
  int _holds = 0;

  /// Bumped each time the lock screen should ask for biometrics on its own:
  /// when it appears, and when the app comes back to it.
  int biometricPrompt = 0;

  /// Sets the lock to match the settings at launch. Call once, before the
  /// first frame, so nothing shows unlocked even for a moment.
  Future<void> start() async {
    current = this;
    _biometricsAvailable = await biometrics.available();
    // A keychain that can't be read keeps it locked: it must never open
    // because the PIN couldn't be looked up.
    try {
      _locked = settings.appLock && await _pinHash() != null;
    } on VaultUnavailable {
      _locked = settings.appLock;
    }
    if (_locked) biometricPrompt++;
    WidgetsBinding.instance.addObserver(this);
    if (_watchIdle) {
      _lastInput = _uptime();
      GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
      HardwareKeyboard.instance.addHandler(_key);
      _idleTimer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => checkIdle(),
      );
    }
    unawaited(_applyPrivacy());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_watchIdle) {
      _idleTimer?.cancel();
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
      HardwareKeyboard.instance.removeHandler(_key);
    }
    super.dispose();
  }

  void _pointer(PointerEvent event) {
    // A mouse moving over the window counts, as a touch or a click does.
    if (event is PointerDownEvent ||
        event is PointerMoveEvent ||
        event is PointerHoverEvent ||
        event is PointerScrollEvent ||
        event is PointerPanZoomUpdateEvent) {
      noteInput();
    }
  }

  bool _key(KeyEvent event) {
    noteInput();
    return false;
  }

  /// A key or the pointer was used: the idle time starts again. Also told
  /// of input that never reaches Flutter (a captured mouse, Windows' system
  /// keys: see CapturedInput).
  void noteInput() => _lastInput = _uptime();

  /// How long with no input locks: Lock After, a minute at least.
  Duration get idleLimit {
    final after = settings.lockAfter.delay;
    return after < minIdle ? minIdle : after;
  }

  /// Locks when the window has been left alone for [idleLimit] (run every
  /// few seconds on a computer). Not while a system prompt or picker is up
  /// ([hold]), which isn't the window being left.
  @visibleForTesting
  void checkIdle() {
    if (_locked || !settings.appLock || _holds > 0) return;
    if (_uptime() - _lastInput >= idleLimit) lock();
  }

  /// Runs [action], which takes the user out of the app for a moment (a file
  /// picker, the system installer, the fingerprint prompt itself), without
  /// that counting as leaving.
  Future<T> hold<T>(Future<T> Function() action) async {
    _holds++;
    try {
      return await action();
    } finally {
      _holds--;
      // Coming back from it is not coming back from the background.
      _leftAt = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (_holds == 0) _leftAt ??= _now();
      case AppLifecycleState.resumed:
        final left = _leftAt;
        _leftAt = null;
        if (left != null && !_locked && settings.appLock) {
          if (_now().difference(left) >= settings.lockAfter.delay) lock();
        } else if (_locked) {
          // Back to a lock screen that is already up: ask again.
          biometricPrompt++;
          notifyListeners();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  void lock() {
    if (_locked || !settings.appLock) return;
    _locked = true;
    // Unlocking is input; the idle time starts from there.
    _lastInput = _uptime();
    biometricPrompt++;
    notifyListeners();
  }

  /// How long until another PIN may be tried; zero when one may now.
  Duration get wait {
    final until = DateTime.fromMillisecondsSinceEpoch(settings.lockWaitUntil);
    var left = until.difference(_now());
    // While running, the system's clock set forward doesn't end it.
    final ends = _waitEnds;
    if (ends != null && settings.lockWaitUntil != 0) {
      final counted = ends - _uptime();
      if (counted > left) left = counted;
    }
    return left.isNegative ? Duration.zero : left;
  }

  /// Wrong PINs left before a wait.
  int get triesLeft => (freeTries - settings.lockFailures).clamp(0, freeTries);

  /// Checks [pin]; unlocks when it is right.
  Future<PinResult> unlockWithPin(String pin) async {
    final result = await checkPin(pin);
    if (result == PinResult.ok) _unlock();
    return result;
  }

  /// Checks [pin] without unlocking: for changing or turning off the lock.
  Future<PinResult> checkPin(String pin) async {
    if (wait > Duration.zero) return PinResult.waiting;
    final String? hash;
    try {
      hash = await _pinHash();
    } on VaultUnavailable {
      return PinResult.unavailable;
    }
    if (hash != null && await hasher.verify(pin, hash)) {
      await settings.setLockFailures(0, 0);
      return PinResult.ok;
    }
    final failures = settings.lockFailures + 1;
    // 30 seconds after the fifth wrong PIN, doubling each time after, up to
    // an hour.
    final over = failures - freeTries;
    final waitFor = over < 0
        ? Duration.zero
        : Duration(seconds: (30 * (1 << over.clamp(0, 7))).clamp(30, 3600));
    await settings.setLockFailures(
      failures,
      waitFor == Duration.zero ? 0 : _now().add(waitFor).millisecondsSinceEpoch,
    );
    _waitEnds = waitFor == Duration.zero ? null : _uptime() + waitFor;
    return PinResult.wrong;
  }

  /// Asks for a fingerprint or face; unlocks when it matches.
  Future<bool> unlockWithBiometrics(String reason) async {
    if (!useBiometrics) return false;
    final ok = await hold(() => biometrics.authenticate(reason));
    if (ok) {
      await settings.setLockFailures(0, 0);
      _unlock();
    }
    return ok;
  }

  void _unlock() {
    if (!_locked) return;
    _locked = false;
    notifyListeners();
  }

  /// Turns the lock on with [pin], or changes the PIN when it is on.
  /// Throws [VaultUnavailable], changing nothing, when the keychain won't
  /// keep it.
  Future<void> setPin(String pin) async {
    await vault.setSecret(_pinSecret, await hasher.hash(pin));
    await settings.setLockPinLength(pin.length);
    await settings.setLockFailures(0, 0);
    await settings.setAppLock(true);
    await _applyPrivacy();
    notifyListeners();
  }

  Future<void> turnOff() async {
    await settings.setAppLock(false);
    // Off is off: a hash the keychain wouldn't let go of is never asked
    // for again, and the next PIN set writes over it.
    try {
      await vault.setSecret(_pinSecret, null);
    } on VaultUnavailable catch (_) {}
    await settings.setLockFailures(0, 0);
    _locked = false;
    await _applyPrivacy();
    notifyListeners();
  }

  /// The way out for a forgotten PIN: [erase] removes everything Periscope
  /// stores, after which there is nothing left to protect.
  Future<void> eraseAndUnlock(Future<void> Function() erase) async {
    await erase();
    _locked = false;
    await _applyPrivacy();
    notifyListeners();
  }

  Future<String?> _pinHash() => vault.secretOrThrow(_pinSecret);

  /// While the lock is on, Android's Recents shows no picture of the app,
  /// which would otherwise show whatever was on screen, sessions included.
  Future<void> _applyPrivacy() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _privacy.invokeMethod<void>('setHidden', settings.appLock);
    } catch (_) {}
  }
}
