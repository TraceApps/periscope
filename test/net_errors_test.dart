import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/net_errors.dart';

void main() {
  test('only a machine that says nothing may be asleep', () {
    expect(mayBeAsleep(TimeoutException('x')), isTrue);
    expect(
      mayBeAsleep('could not connect: Connection timed out (os error 110)'),
      isTrue,
    );
    expect(mayBeAsleep('No route to host (os error 113)'), isTrue);
    expect(
      mayBeAsleep(
        const SocketException('x', osError: OSError('No route to host', 113)),
      ),
      isTrue,
    );
    // Refused means it's awake, with nothing on that port; a name that
    // doesn't resolve isn't a sleeping machine either.
    expect(mayBeAsleep('Connection refused (os error 111)'), isFalse);
    expect(mayBeAsleep('Failed host lookup: nas.lan'), isFalse);
  });
}
