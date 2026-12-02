// The one rule for a tag, a computer's and a saved host's alike, wherever
// it's typed: the server's (devices.rs clean_tags), the app's
// (lib/features/hosts/data/tags.dart) and this. tests/tags.test.mjs, the
// app's test/clean_tag_test.dart and the server's hosts_bulk_tests hold the
// same cases.

/** How many tags a computer or a saved host can have (devices.rs MAX_TAGS). */
export const MAX_TAGS = 20;

/** [typed] as a tag is kept: lowercase, without a leading #, anything but
 *  letters, digits, dashes and dots made a dash, at most 24, no dash at
 *  either end. Empty if nothing's left. */
export function cleanTag(typed) {
  const t = String(typed ?? '').trim().replace(/^#+/, '').toLowerCase();
  const kept = [...t].map((c) => (/^[\p{L}\p{N}.-]$/u.test(c) ? c : '-')).slice(0, 24).join('');
  return kept.replace(/^-+|-+$/g, '');
}

/** [tags] as they're kept: each clean, once, sorted, at most [MAX_TAGS]. */
export function cleanTags(tags) {
  return [...new Set((tags ?? []).map(cleanTag).filter(Boolean))].sort().slice(0, MAX_TAGS);
}

/** What to say after a bulk Add Tag or Remove Tag that didn't fail anywhere,
 *  from how many of the [total] it changed anything for (the app's
 *  tagSummary): 'all', 'some' or 'none'. */
export function tagSummary(changed, total) {
  return changed >= total ? 'all' : changed === 0 ? 'none' : 'some';
}
