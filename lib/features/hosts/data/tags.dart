/// The one rule for a tag, a computer's and a saved host's alike, wherever
/// it's typed: the server's (devices.rs clean_tags), the web console's
/// (lib/tags.js), and this. test/clean_tag_test.dart, the server's
/// hosts_bulk_tests and the web's tests/tags.test.mjs hold the same cases.
library;

/// How many tags a computer or a saved host can have (devices.rs MAX_TAGS).
const int maxTags = 20;

/// [typed] as a tag is kept, a computer's and a saved host's alike, as the
/// server keeps a computer's (devices.rs clean_tags): lowercase, without a
/// leading #, anything but letters, digits, dashes and dots made a dash, at
/// most 24, no dash at either end. Empty if nothing's left.
String cleanTag(String typed) {
  var t = typed.trim();
  while (t.startsWith('#')) {
    t = t.substring(1);
  }
  final kept = t
      .toLowerCase()
      .runes
      .map((r) {
        final c = String.fromCharCode(r);
        final letterOrDigit = RegExp(
          r'^[\p{L}\p{N}]$',
          unicode: true,
        ).hasMatch(c);
        return letterOrDigit || c == '-' || c == '.' ? c : '-';
      })
      .take(24)
      .join();
  return kept.replaceAll(RegExp(r'^-+|-+$'), '');
}

/// [tags] as they're kept: each clean ([cleanTag]), once, sorted, at most
/// [maxTags].
List<String> cleanTags(Iterable<String> tags) {
  final out = <String>{
    for (final t in tags)
      if (cleanTag(t).isNotEmpty) cleanTag(t),
  }.toList()..sort();
  return out.length > maxTags ? out.sublist(0, maxTags) : out;
}

/// What a bulk Add Tag or Remove Tag did to something that had [tags]
/// (clean), as the server's `retag` words it: its tags afterwards, the
/// sentence's kind, and whether anything changed. Never "added" or
/// "removed" of something that wasn't.
({List<String> tags, Retagged what}) retag(
  List<String> tags,
  String tag, {
  required bool add,
}) {
  final had = tags.contains(tag);
  if (add && had) return (tags: tags, what: Retagged.alreadyHad);
  if (!add && !had) return (tags: tags, what: Retagged.didNotHave);
  if (add && tags.length >= maxTags) return (tags: tags, what: Retagged.full);
  return add
      ? (tags: <String>[...tags, tag]..sort(), what: Retagged.added)
      : (
          tags: <String>[
            for (final t in tags)
              if (t != tag) t,
          ],
          what: Retagged.removed,
        );
}

/// How a bulk tag action went for one thing.
enum Retagged {
  added,
  removed,
  alreadyHad,
  didNotHave,

  /// It has as many tags as it can: the one outcome that's a failure.
  full;

  bool get changed => this == added || this == removed;
}

/// What to say after a bulk tag action that didn't fail anywhere: which of
/// the four summaries applies to [changed] of [total] things.
enum TagSummary { all, some, none }

TagSummary tagSummary(int changed, int total) =>
    changed >= total
        ? TagSummary.all
        : changed == 0
        ? TagSummary.none
        : TagSummary.some;
