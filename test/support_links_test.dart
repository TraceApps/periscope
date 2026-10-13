import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/settings/support_screen.dart';

/// The app's Support page and the web console's send people to the same
/// places, and hide the GitHub ones together while the repository is
/// private.
void main() {
  test('the app and the web console support the same places', () {
    final app = File('lib/features/settings/support_screen.dart')
        .readAsStringSync();
    final web = File('rust/crates/periscope-server/web/src/lib/support.js')
        .readAsStringSync();
    Set<String> urls(String source) => {
      for (final m in RegExp(r"'(https://[^']+)'").allMatches(source))
        // Each says where the person came from.
        m.group(1)!.replaceAll(RegExp(r'metadata_from=\w+'), ''),
    };
    final appUrls = urls(app.replaceAll(RegExp(r"'\s*\n\s*'"), ''));
    expect(appUrls, hasLength(6));
    expect(urls(web), appUrls);
    expect(
      web.contains('export const REPO_PUBLIC = ${SupportSettings.repoPublic};'),
      isTrue,
      reason: 'REPO_PUBLIC in support.js and SupportSettings.repoPublic differ',
    );
  });
}
