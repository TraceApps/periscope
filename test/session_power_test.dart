// A session's More offers Power where it can work: a saved host's machine,
// or a server computer for whoever manages it, never one only shared with
// you nor a help session's (the server refuses those), as the browser
// viewer's More (web tests/viewer-power.test.mjs) and the host card's menu.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final app = File(
    'lib/features/session/remote_session_screen.dart',
  ).readAsStringSync();

  test('Power in More is gated as the card menu gates it', () {
    expect(
      app,
      contains(
        "if (!_host.id.startsWith('quick:') &&\n"
        '              (!_host.fromServer || serverPower(context, _host)))',
      ),
    );
  });
}
