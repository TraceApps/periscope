import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/lock/app_lock.dart';
import 'package:periscope/features/lock/lock_screen.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/l10n/l10n.dart';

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

class _PlainHasher extends PinHasher {
  const _PlainHasher();
  @override
  Future<String> hash(String pin) async => 'h:$pin';
  @override
  Future<bool> verify(String pin, String hash) async => hash == 'h:$pin';
}

class _NoBiometrics extends Biometrics {
  @override
  Future<bool> available() async => false;
  @override
  Future<bool> authenticate(String reason) async => false;
}

/// A fingerprint prompt the test answers when it likes.
class _PromptBiometrics extends Biometrics {
  Completer<bool>? pending;
  int prompts = 0;
  @override
  Future<bool> available() async => true;
  @override
  Future<bool> authenticate(String reason) {
    prompts++;
    return (pending = Completer<bool>()).future;
  }
}

void main() {
  /// A locked app with PIN 2580. The settings file is real I/O, which a
  /// widget test's fake clock does not run, hence runAsync.
  Future<(AppLock, Directory)> locked(
    WidgetTester tester, {
    Biometrics? biometrics,
  }) async {
    final result = await tester.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('periscope_lockui_');
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      final lock = AppLock(
        settings: settings,
        vault: _MemoryVault(),
        hasher: const _PlainHasher(),
        biometrics: biometrics ?? _NoBiometrics(),
        privacyChannel: const MethodChannel('test/privacy'),
      );
      await lock.start();
      await lock.setPin('2580');
      return (lock, dir);
    });
    final (lock, dir) = result!;
    addTearDown(() {
      lock.dispose();
      dir.deleteSync(recursive: true);
    });
    lock.lock();
    return (lock, dir);
  }

  /// Lets the settings writes that checking a PIN makes finish.
  Future<void> settleIo(WidgetTester tester) async {
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<List<String>> pump(WidgetTester tester, AppLock lock) async {
    final typedBehind = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) =>
            LockGate(lock: lock, onErase: () async {}, child: child!),
        home: Focus(
          autofocus: true,
          onKeyEvent: (_, e) {
            if (e is KeyDownEvent) typedBehind.add(e.logicalKey.keyLabel);
            return KeyEventResult.handled;
          },
          child: const Text('Behind'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return typedBehind;
  }

  testWidgets('covers the app; a typed PIN unlocks without reaching it', (
    tester,
  ) async {
    final (lock, _) = await locked(tester);
    final behind = await pump(tester, lock);
    expect(find.text('Periscope Is Locked'), findsOneWidget);

    for (final k in <LogicalKeyboardKey>[
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit0,
    ]) {
      await tester.sendKeyEvent(k);
    }
    await settleIo(tester);
    expect(lock.locked, isFalse);
    expect(find.text('Periscope Is Locked'), findsNothing);
    expect(behind, isEmpty);
  });

  testWidgets('with biometrics, the PIN pad waits behind the prompt', (
    tester,
  ) async {
    final bio = _PromptBiometrics();
    final (lock, _) = await locked(tester, biometrics: bio);
    await pump(tester, lock);
    expect(bio.prompts, 1);
    expect(
      find.text('Use your fingerprint or face to unlock.'),
      findsOneWidget,
    );
    expect(find.text('Use PIN'), findsOneWidget);
    expect(find.text('Forgot Your PIN?'), findsNothing);

    // Canceled: now the PIN pad.
    bio.pending!.complete(false);
    await settleIo(tester);
    expect(find.text('Enter your PIN.'), findsOneWidget);
    expect(find.text('Forgot Your PIN?'), findsOneWidget);
  });

  testWidgets('Use PIN shows the pad; a fingerprint still unlocks', (
    tester,
  ) async {
    final bio = _PromptBiometrics();
    final (lock, _) = await locked(tester, biometrics: bio);
    await pump(tester, lock);
    await tester.tap(find.text('Use PIN'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your PIN.'), findsOneWidget);
    bio.pending!.complete(true);
    await settleIo(tester);
    expect(lock.locked, isFalse);
  });

  testWidgets('a wrong PIN says so and stays locked', (tester) async {
    final (lock, _) = await locked(tester);
    await pump(tester, lock);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('1'));
      await tester.pump();
    }
    await settleIo(tester);
    expect(lock.locked, isTrue);
    expect(find.textContaining('Wrong PIN'), findsOneWidget);
  });

  testWidgets('a keychain that can\'t be read is said, not a wrong PIN', (
    tester,
  ) async {
    final (lock, _) = await locked(tester);
    (lock.vault as _MemoryVault).unavailable = true;
    await pump(tester, lock);
    for (final d in '2580'.split('')) {
      await tester.tap(find.text(d));
      await tester.pump();
    }
    await settleIo(tester);
    expect(lock.locked, isTrue);
    expect(find.textContaining('keychain is locked or unavailable'), findsOneWidget);
    expect(find.textContaining('Wrong PIN'), findsNothing);
    expect(lock.triesLeft, AppLock.freeTries);
  });

  testWidgets('Forgot Your PIN offers erasing, which unlocks', (tester) async {
    final (lock, _) = await locked(tester);
    await pump(tester, lock);
    await tester.tap(find.text('Forgot Your PIN?'));
    await tester.pumpAndSettle();
    expect(find.text('Erase Everything'), findsOneWidget);
    await tester.tap(find.text('Erase Everything'));
    await settleIo(tester);
    expect(lock.locked, isFalse);
  });

  testWidgets('fits a phone on its side', (tester) async {
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final (lock, _) = await locked(tester);
    await pump(tester, lock);
    expect(tester.takeException(), isNull);
    expect(find.text('Periscope Is Locked'), findsOneWidget);
  });
}
