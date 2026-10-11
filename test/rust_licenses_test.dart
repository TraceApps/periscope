import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Licenses pages list what's shipped from generated files (the app's
/// Rust crates; everything in the server's image, for the web console's);
/// this fails when rust/Cargo.lock or the web's package-lock.json changes
/// without them being regenerated.
void main() {
  test('the Rust license list matches Cargo.lock', () {
    final json = jsonDecode(
      utf8.decode(
        gzip.decode(File('assets/licenses/rust.json.gz').readAsBytesSync()),
      ),
    ) as Map<String, Object?>;
    final lock = sha256
        .convert(File('rust/Cargo.lock').readAsBytesSync())
        .toString();
    expect(
      json['cargoLockSha256'],
      lock,
      reason: 'Run tool/rust_licenses.py after changing Rust dependencies.',
    );
    final entries = (json['entries'] as List<Object?>).cast<Map>();
    final crates = <String>{
      for (final e in entries) ...(e['packages'] as List).cast<String>(),
    };
    expect(crates.any((c) => c.startsWith('ironrdp-connector ')), isTrue);
    expect(crates.any((c) => c.startsWith('vnc-rs ')), isTrue);
    expect(crates.any((c) => c.startsWith('periscope')), isFalse);
  });

  test("the server's license list matches both lock files", () {
    final json = jsonDecode(
      utf8.decode(
        gzip.decode(
          File('rust/crates/periscope-server/licenses.json.gz')
              .readAsBytesSync(),
        ),
      ),
    ) as Map<String, Object?>;
    String hash(String path) =>
        sha256.convert(File(path).readAsBytesSync()).toString();
    const reason = 'Run tool/rust_licenses.py after changing dependencies.';
    expect(json['cargoLockSha256'], hash('rust/Cargo.lock'), reason: reason);
    expect(
      json['packageLockSha256'],
      hash('rust/crates/periscope-server/web/package-lock.json'),
      reason: reason,
    );
  });
}
