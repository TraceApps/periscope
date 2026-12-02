import '../../../l10n/l10n.dart';

/// Remove Person: what removing someone takes with it, as the server counts
/// it (GET /api/people/{id}/removal: computers, deploy_keys, invites,
/// reset_links, share_links). The web console's words, rule for rule
/// (web/src/lib/removal.js), with the same test.
///
/// The confirmation's lines: signed out and deleted, then each thing that
/// becomes yours or stops working (nothing they could use is handed on), leaving out what they have none of.
/// Without counts (an older server), the general sentence.
List<String> removalLines(AppLocalizations l, Map<String, Object?>? c) {
  if (c == null) return <String>[l.peopleRemoveBody];
  int n(String k) => (c[k] as num?)?.toInt() ?? 0;
  return <String>[
    l.peopleRemoveSignedOut,
    if (n('computers') > 0) l.peopleRemoveComputers(n('computers')),
    if (n('deploy_keys') > 0) l.peopleRemoveKeys(n('deploy_keys')),
    if (n('invites') > 0) l.peopleRemoveInvites(n('invites')),
    if (n('reset_links') > 0) l.peopleRemoveResets(n('reset_links')),
    if (n('share_links') > 0) l.peopleRemoveLinks(n('share_links')),
  ];
}
