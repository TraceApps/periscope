import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/platform/hardware_keyboard_state.dart';

/// Whether a keyboard is attached decides whether the on-screen key bars are
/// shown, so it has to answer on the way in and keep up afterwards: a
/// keyboard is as easily unplugged as plugged in.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.periscope/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('it asks once on start, and takes the answer', () async {
    var asked = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'hasKeyboard') {
        asked++;
        return true;
      }
      return null;
    });
    final state = HardwareKeyboardState.instance;
    await state.start(android: true);
    expect(state.value, isTrue);
    expect(asked, 1);

    // Started once per run: a second call is not a second question.
    await state.start(android: true);
    expect(asked, 1);
  });

  test('a keyboard plugged in or pulled out afterwards is heard', () async {
    final state = HardwareKeyboardState.instance;
    final seen = <bool>[];
    void listener() => seen.add(state.value);
    state.addListener(listener);
    addTearDown(() => state.removeListener(listener));

    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('keyboard', false),
      ),
      (_) {},
    );
    expect(state.value, isFalse);
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('keyboard', true),
      ),
      (_) {},
    );
    expect(state.value, isTrue);
    expect(seen, <bool>[false, true]);
  });

  test('off Android it asks nothing and stays false', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      fail('a desktop has no such channel to call');
    });
    // A fresh notifier, since the singleton has already started above.
    final state = HardwareKeyboardState.forTest();
    await state.start(android: false);
    expect(state.value, isFalse);
  });
}
