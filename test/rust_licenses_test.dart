import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Licenses page lists the Rust crates from a generated file; this
/// fails when rust/Cargo.lock changes without it being regenerated.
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
}
