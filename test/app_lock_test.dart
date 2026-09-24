import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/lock/app_lock.dart';
import 'package:periscope/features/vault/vault.dart';

class _MemoryVault extends Vault {
  final Map<String, String> secrets = <String, String>{};

  @override
  Future<String?> secret(String name) async => secrets[name];

  @override
  Future<void> setSecret(String name, String? value) async {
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
  late AppLock lock;

  Future<AppLock> make() async {
    final l = AppLock(
      settings: settings,
      vault: vault,
      hasher: const _PlainHasher(),
      biometrics: bio,
      now: () => now,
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
      await lock.unlockWithPin('0000');
      expect(lock.wait, const Duration(seconds: 60));
      now = now.add(const Duration(seconds: 61));
      expect(await lock.unlockWithPin('1234'), PinResult.ok);
    },
  );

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
