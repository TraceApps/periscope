import '../../../l10n/l10n.dart';

/// Whose a server's computer is, as its card says it under the name: a
/// help session's helper, who shared it, whose it is (an admin's view of
/// someone else's), or who its owner shared it with; null for one's own,
/// unshared. The web console's computerOwnerLine (web/src/lib/owner.js)
/// says the same; test/owner_line_test.dart and web tests/owner.test.mjs
/// run the same cases.
String? computerOwnerLine(
  AppLocalizations l, {
  bool temporary = false,
  bool mine = true,
  bool manage = true,
  String owner = '',
  int sharedWith = 0,
}) {
  if (temporary) return l.computersHelpSessionFor(owner);
  if (!mine && !manage) return l.hostSharedBy(owner);
  if (!mine) return l.hostBelongsTo(owner);
  return sharedWith > 0 ? l.computersSharedWithPeople(sharedWith) : null;
}

/// The same for a saved host: who shared it ([sharedBy], someone else's),
/// or who one's own is shared with (everyone, or [people] people);
/// [sharedOut] alone (an older server, which doesn't say with whom) is
/// Shared.
String? hostOwnerLine(
  AppLocalizations l, {
  String? sharedBy,
  bool everyone = false,
  int people = 0,
  bool sharedOut = false,
}) {
  if (sharedBy != null && sharedBy.isNotEmpty) return l.hostSharedBy(sharedBy);
  if (everyone) return l.computersSharedWithEveryone;
  if (people > 0) return l.computersSharedWithPeople(people);
  return sharedOut ? l.hostShared : null;
}
