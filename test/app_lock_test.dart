import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/lock/app_lock.dart';
import 'package:periscope/features/session/captured_input.dart';
import 'package:periscope/features/vault/vault.dart';

class _MemoryVault extends Vault {
  final Map<String, String> secrets = <String, String>{};

  /// The system keychain locked or missing: every read and write throws, as
  /// the real one does.
  bool unavailable = false;

  @override
  Future<String?> secretOrThrow(String name) async {
    if (unavailable) throw const VaultUnavailable('locked');
    return secrets[name];
  }

  @override
  Future<void> setSecret(String name, String? value) async {
    if (unavailable) throw const VaultUnavailable('locked');
    if (value == null) {
      secrets.remove(name);
    } else {
      secrets[name] = value;
    }
  }
}

/// Reversible, so the tests stay fast; the real one is Argon2id in Rust.
class _PlainHasher extends PinHasher {
  const _PlainHasher();
  @override
  Future<String> hash(String pin) async => 'h:$pin';
  @override
  Future<bool> verify(String pin, String hash) async => hash == 'h:$pin';
}

class _FakeBiometrics extends Biometrics {
  bool has = true;
  bool answer = true;
  int asked = 0;
  @override
  Future<bool> available() async => has;
  @override
  Future<bool> authenticate(String reason) async {
    asked++;
    return answer;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late SettingsStore settings;
  late _MemoryVault vault;
  late _FakeBiometrics bio;
  late DateTime now;
  // Time that only moves forward, for idle time and waits.
  late Duration up;
  late AppLock lock;

  Future<AppLock> make({bool idle = false}) async {
    final l = AppLock(
      settings: settings,
      vault: vault,
      hasher: const _PlainHasher(),
      biometrics: bio,
      now: () => now,
      uptime: () => up,
      watchIdle: idle,
      privacyChannel: const MethodChannel('test/privacy'),
    );
    await l.start();
    return l;
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('periscope_lock_');
    settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    vault = _MemoryVault();
    bio = _FakeBiometrics();
    now = DateTime(2026, 9, 24, 12);
    up = const Duration(hours: 1);
    lock = await make();
  });

  tearDown(() {
    lock.dispose();
    dir.deleteSync(recursive: true);
  });

  test('off by default, and never locked', () {
    expect(settings.appLock, isFalse);
    expect(lock.locked, isFalse);
    lock.lock();
    expect(lock.locked, isFalse);
  });

  test('setting a PIN turns the lock on; a relaunch starts locked', () async {
    await lock.setPin('482913');
    expect(settings.appLock, isTrue);
    expect(settings.lockPinLength, 6);
    expect(vault.secrets['lockPin'], 'h:482913');
    expect(lock.locked, isFalse, reason: 'setting it up is not locking out');
    lock.dispose();
    lock = await make();
    expect(lock.locked, isTrue);
  });

  test('a keychain that can\'t be read keeps it locked, and a PIN tried then '
      'is not counted wrong', () async {
    await lock.setPin('1234');
    lock.dispose();
    // At launch: locked, never opened because the PIN couldn't be read.
    vault.unavailable = true;
    lock = await make();
    expect(lock.locked, isTrue);
    // The right PIN can't be checked: said as such, nothing counted.
    expect(await lock.unlockWithPin('1234'), PinResult.unavailable);
    expect(await lock.unlockWithPin('9999'), PinResult.unavailable);
    expect(lock.locked, isTrue);
    expect(lock.triesLeft, AppLock.freeTries);
    expect(lock.wait, Duration.zero);
    // Back: the right PIN works.
    vault.unavailable = false;
    expect(await lock.unlockWithPin('1234'), PinResult.ok);
    expect(lock.locked, isFalse);
  });

  test('setting a PIN with no keychain leaves the lock as it was', () async {
    vault.unavailable = true;
    await expectLater(lock.setPin('1234'), throwsA(isA<VaultUnavailable>()));
    expect(settings.appLock, isFalse);
    // Turning it off still turns it off.
    vault.unavailable = false;
    await lock.setPin('1234');
    vault.unavailable = true;
    await lock.turnOff();
    expect(settings.appLock, isFalse);
  });

  test('the right PIN unlocks, a wrong one does not', () async {
    await lock.setPin('1234');
    lock.lock();
    expect(await lock.unlockWithPin('9999'), PinResult.wrong);
    expect(lock.locked, isTrue);
    expect(lock.triesLeft, AppLock.freeTries - 1);
    expect(await lock.unlockWithPin('1234'), PinResult.ok);
    expect(lock.locked, isFalse);
    expect(lock.triesLeft, AppLock.freeTries, reason: 'success resets');
  });

  test(
    'five wrong PINs earn a wait that doubles and survives a relaunch',
    () async {
      await lock.setPin('1234');
      lock.lock();
      for (var i = 0; i < AppLock.freeTries - 1; i++) {
        await lock.unlockWithPin('0000');
      }
      expect(lock.wait, Duration.zero);
      await lock.unlockWithPin('0000');
      expect(lock.wait, const Duration(seconds: 30));
      // Even the right PIN waits.
      expect(await lock.unlockWithPin('1234'), PinResult.waiting);
      expect(lock.locked, isTrue);

      lock.dispose();
      lock = await make();
      expect(lock.wait, const Duration(seconds: 30));

      now = now.add(const Duration(seconds: 31));
      up += const Duration(seconds: 31);
      await lock.unlockWithPin('0000');
      expect(lock.wait, const Duration(seconds: 60));
      now = now.add(const Duration(seconds: 61));
      up += const Duration(seconds: 61);
      expect(await lock.unlockWithPin('1234'), PinResult.ok);
    },
  );

  test('setting the system clock forward does not end a wait', () async {
    await lock.setPin('1234');
    lock.lock();
    for (var i = 0; i < AppLock.freeTries; i++) {
      await lock.unlockWithPin('0000');
    }
    expect(lock.wait, const Duration(seconds: 30));
    // The wall clock jumps a day; only 5 seconds really passed.
    now = now.add(const Duration(days: 1));
    up += const Duration(seconds: 5);
    expect(lock.wait, const Duration(seconds: 25));
    expect(await lock.unlockWithPin('1234'), PinResult.waiting);
    up += const Duration(seconds: 25);
    expect(await lock.unlockWithPin('1234'), PinResult.ok);
  });

  group('a computer left alone', () {
    setUp(() async {
      lock.dispose();
      lock = await make(idle: true);
      await lock.setPin('1234');
      await settings.setLockAfter(LockAfter.fiveMinutes);
    });

    test('locks after Lock After with no input', () {
      up += const Duration(minutes: 4);
      lock.checkIdle();
      expect(lock.locked, isFalse);
      up += const Duration(minutes: 1);
      lock.checkIdle();
      expect(lock.locked, isTrue);
    });

    test('a key or the pointer starts the time again', () {
      up += const Duration(minutes: 4);
      lock.noteInput();
      up += const Duration(minutes: 4);
      lock.checkIdle();
      expect(lock.locked, isFalse);
    });

    test('Immediately waits a minute of no input, not none', () async {
      await settings.setLockAfter(LockAfter.immediately);
      up += const Duration(seconds: 50);
      lock.checkIdle();
      expect(lock.locked, isFalse);
      up += const Duration(seconds: 10);
      lock.checkIdle();
      expect(lock.locked, isTrue);
    });

    test('a system prompt up is not the window left alone', () async {
      await lock.hold(() async {
        up += const Duration(minutes: 10);
        lock.checkIdle();
      });
      expect(lock.locked, isFalse);
    });

    test('a captured mouse or system key is input, and nothing goes on '
        'while locked', () async {
      var released = 0;
      final captured = CapturedInput(lock: lock, release: () => released++);
      addTearDown(captured.dispose);
      // Working with the mouse captured (Flutter sees none of it).
      up += const Duration(minutes: 4);
      expect(captured.take(), isTrue);
      up += const Duration(minutes: 4);
      lock.checkIdle();
      expect(lock.locked, isFalse, reason: 'the captured mouse moved 4 min ago');
      // Left alone: locks, and the mouse and keys are let go, once.
      up += const Duration(minutes: 2);
      lock.checkIdle();
      expect(lock.locked, isTrue);
      expect(released, 1);
      expect(captured.take(), isFalse, reason: 'nothing behind the lock screen');
      lock.lock();
      expect(released, 1);
      // Unlocked: taken again only when the person takes them.
      expect(await lock.unlockWithPin('1234'), PinResult.ok);
      expect(released, 1);
      expect(captured.take(), isTrue);
    });

    test('nothing locks with the lock off', () async {
      await lock.turnOff();
      up += const Duration(hours: 1);
      lock.checkIdle();
      expect(lock.locked, isFalse);
    });
  });

  testWidgets('a key press or a mouse move is input', (tester) async {
    // Files and the vault are real work: outside the test's own clock.
    await tester.runAsync(() async {
      lock.dispose();
      lock = await make(idle: true);
      await lock.setPin('1234');
      await settings.setLockAfter(LockAfter.oneMinute);
    });
    await tester.pumpWidget(const SizedBox());
    up += const Duration(seconds: 50);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    up += const Duration(seconds: 50);
    lock.checkIdle();
    expect(lock.locked, isFalse, reason: 'the key was 50 s ago');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    await mouse.moveTo(const Offset(20, 20));
    up += const Duration(seconds: 50);
    lock.checkIdle();
    expect(lock.locked, isFalse, reason: 'the mouse moved 50 s ago');
    up += const Duration(seconds: 15);
    lock.checkIdle();
    expect(lock.locked, isTrue);
    await mouse.removePointer();
    await tester.runAsync(() async {
      lock.dispose();
      lock = await make();
    });
  });

  group('time away', () {
    setUp(() async {
      await lock.setPin('1234');
      await settings.setLockAfter(LockAfter.oneMinute);
    });

    void away(Duration d) {
      lock.didChangeAppLifecycleState(AppLifecycleState.hidden);
      lock.didChangeAppLifecycleState(AppLifecycleState.paused);
      now = now.add(d);
      lock.didChangeAppLifecycleState(AppLifecycleState.hidden);
      lock.didChangeAppLifecycleState(AppLifecycleState.resumed);
    }

    test('a short trip away stays unlocked', () {
      away(const Duration(seconds: 30));
      expect(lock.locked, isFalse);
    });

    test('longer than Lock After locks', () {
      away(const Duration(minutes: 2));
      expect(lock.locked, isTrue);
    });

    test('Immediately locks on any return', () async {
      await settings.setLockAfter(LockAfter.immediately);
      away(Duration.zero);
      expect(lock.locked, isTrue);
    });

    test('a file picker is not leaving', () async {
      await settings.setLockAfter(LockAfter.immediately);
      await lock.hold(() async {
        away(const Duration(minutes: 5));
      });
      expect(lock.locked, isFalse);
    });

    test('a notification shade pull (inactive only) is not leaving', () async {
      await settings.setLockAfter(LockAfter.immediately);
      lock.didChangeAppLifecycleState(AppLifecycleState.inactive);
      lock.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(lock.locked, isFalse);
    });
  });

  test('biometrics unlock only when offered and matched', () async {
    await lock.setPin('1234');
    lock.lock();
    bio.answer = false;
    expect(await lock.unlockWithBiometrics('r'), isFalse);
    expect(lock.locked, isTrue);
    bio.answer = true;
    await settings.setLockBiometric(false);
    expect(await lock.unlockWithBiometrics('r'), isFalse);
    expect(bio.asked, 1, reason: 'turned off, it is not even asked');
    await settings.setLockBiometric(true);
    expect(await lock.unlockWithBiometrics('r'), isTrue);
    expect(lock.locked, isFalse);
  });

  test('without biometric hardware, they are never offered', () async {
    bio.has = false;
    lock.dispose();
    lock = await make();
    expect(lock.biometricsAvailable, isFalse);
    expect(lock.useBiometrics, isFalse);
  });

  test('turning off removes the PIN', () async {
    await lock.setPin('1234');
    await lock.turnOff();
    expect(settings.appLock, isFalse);
    expect(vault.secrets, isEmpty);
    lock.dispose();
    lock = await make();
    expect(lock.locked, isFalse);
  });

  test('erasing unlocks', () async {
    await lock.setPin('1234');
    lock.lock();
    var erased = false;
    await lock.eraseAndUnlock(() async => erased = true);
    expect(erased, isTrue);
    expect(lock.locked, isFalse);
  });
}
