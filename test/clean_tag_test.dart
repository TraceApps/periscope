import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/computer_bulk.dart';

/// A tag as the server keeps a computer's (devices.rs clean_tags, whose test
/// hosts_bulk_tests uses the same cases): a saved host tagged with
/// computers gets the very same tag.
void main() {
  test('a tag is kept as a computer\'s is', () {
    expect(cleanTag('Web Server'), 'web-server');
    expect(cleanTag('#lab'), 'lab');
    expect(cleanTag('  v1.2_beta '), 'v1.2-beta');
    expect(cleanTag('--edge--'), 'edge');
    expect(cleanTag('Café'), 'café');
    expect(cleanTag('a' * 30), 'a' * 24);
    expect(cleanTag('!!!'), '');
  });
}
