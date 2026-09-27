import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/platform/system_key_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.periscope/keyboard');
  final calls = <Object?>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'capture');
      calls.add(call.arguments);
      return call.arguments;
    });
  });

  test('one session at a time holds the keys; only it lets go', () async {
    final capture = SystemKeyCapture.instance;
    final a = Object();
    final b = Object();
    await capture.claim(a);
    expect(calls, <Object?>[true]);
    expect(capture.value, isTrue);

    // Another session takes over without the keys changing hands here.
    await capture.claim(b);
    expect(calls, <Object?>[true]);

    await capture.release(a);
    expect(calls, <Object?>[true], reason: 'a no longer holds them');
    expect(capture.value, isTrue);

    await capture.release(b);
    expect(calls, <Object?>[true, false]);
    expect(capture.value, isFalse);
  });

  test("keys taken on Windows reach the holder's handler", () async {
    final capture = SystemKeyCapture.instance;
    final owner = Object();
    final got = <(String, bool)>[];
    await capture.claim(owner, onKey: (k, down) => got.add((k, down)));
    Future<void> fromPlatform(String key, bool down) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            MethodCall('key', <String, Object>{'key': key, 'down': down}),
          ),
          (_) {},
        );
    await fromPlatform('metaLeft', true);
    await fromPlatform('metaLeft', false);
    expect(got, <(String, bool)>[('metaLeft', true), ('metaLeft', false)]);

    await capture.release(owner);
    await fromPlatform('tab', true);
    expect(got.length, 2, reason: 'nobody holds the keys now');
  });

  test('each system key becomes the key event it stands for', () {
    final down = systemKeyEvent('metaLeft', down: true)!;
    expect(down, isA<KeyDownEvent>());
    expect(down.physicalKey, PhysicalKeyboardKey.metaLeft);
    expect(down.logicalKey, LogicalKeyboardKey.metaLeft);
    expect(
      systemKeyEvent('tab', down: true, repeat: true),
      isA<KeyRepeatEvent>(),
    );
    expect(systemKeyEvent('f4', down: false), isA<KeyUpEvent>());
    expect(systemKeyEvent('space', down: true)!.character, ' ');
    expect(systemKeyEvent('volumeUp', down: true), isNull);
    // Every name the Windows side can send is known here.
    final cpp = File('windows/runner/flutter_window.cpp').readAsStringSync();
    final body = cpp.substring(
      cpp.indexOf('SystemKeyName('),
      cpp.indexOf('bool Held('),
    );
    final names = RegExp(r'return "(\w+)";')
        .allMatches(body)
        .map((m) => m[1]!)
        .toList();
    expect(names, hasLength(6));
    for (final name in names) {
      expect(systemKeyEvent(name, down: true), isNotNull, reason: name);
    }
  });
}
