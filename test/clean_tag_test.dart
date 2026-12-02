import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/data/tags.dart';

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
    expect(cleanTag('a' * 30), 'a' * 30);
    expect(cleanTag('a' * 50), 'a' * 40);
    // Two long tags alike in their first 24 stay two.
    expect(
      cleanTags(<String>[
        'kitchen-and-living-room-left',
        'kitchen-and-living-room-right',
      ]).length,
      2,
    );
    // Letters keep their combining marks: Devanagari, Thai.
    expect(cleanTag('हिन्दी'), 'हिन्दी');
    expect(cleanTag('ภาษาไทย'), 'ภาษาไทย');
    expect(cleanTag('ห้องนั่งเล่น'), 'ห้องนั่งเล่น');
    // Symbols aren't letters.
    expect(cleanTag('Ⓐb'), 'b');
    expect(cleanTag('!!!'), '');
  });

  test('a host keeps each tag once, sorted, as many as a computer can have '
      '(the web\'s tests/tags.test.mjs)', () {
    expect(cleanTags(<String>['Home Lab', '#NAS', 'home lab', '!!!', ' ']), <
      String
    >['home-lab', 'nas']);
    expect(
      cleanTags(<String>[for (var i = 0; i < 30; i++) 't$i']).length,
      maxTags,
    );
  });

  test('retagging says what happened, as the server\'s retag does', () {
    const tags = <String>['lab'];
    final added = retag(tags, 'work', add: true);
    expect(added.tags, <String>['lab', 'work']);
    expect(added.what, Retagged.added);
    expect(retag(tags, 'lab', add: true).what, Retagged.alreadyHad);
    final removed = retag(tags, 'lab', add: false);
    expect(removed.tags, isEmpty);
    expect(removed.what, Retagged.removed);
    // Never "removed" of a tag it didn't have.
    expect(retag(tags, 'work', add: false).what, Retagged.didNotHave);
    final full = <String>[for (var i = 0; i < maxTags; i++) 't$i'];
    expect(retag(full, 'one-more', add: true).what, Retagged.full);
    expect(Retagged.alreadyHad.changed, isFalse);
    expect(Retagged.didNotHave.changed, isFalse);
    expect(Retagged.full.changed, isFalse);
  });

  test('a bulk tag summary says what is true of all of them', () {
    expect(tagSummary(3, 3), TagSummary.all);
    expect(tagSummary(1, 3), TagSummary.some);
    expect(tagSummary(0, 3), TagSummary.none);
  });
}
