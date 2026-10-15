import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/files/transfer_cancel.dart';

void main() {
  test('Cancel tells whatever waits on the other end, once', () {
    final cancel = TransferCancel();
    var told = 0;
    cancel.onCancel(() => told++);
    expect(cancel.check, returnsNormally);
    cancel
      ..cancel()
      ..cancel();
    expect(told, 1);
    expect(cancel.cancelled, isTrue);
    expect(cancel.check, throwsA(isA<TransferCancelled>()));
    // A hook added after Cancel runs at once (a transfer that starts its
    // wait just after).
    cancel.onCancel(() => told++);
    expect(told, 2);
  });
}
