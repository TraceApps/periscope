import { t } from './i18n.js';

/** Whose a server's computer is, as its card says it under the name: a
 *  help session's helper, who shared it, whose it is (an admin's view of
 *  someone else's), or who its owner shared it with; null for one's own,
 *  unshared. The app's computerOwnerLine (lib/features/hosts/data/
 *  owner_line.dart) says the same; tests/owner.test.mjs and
 *  test/owner_line_test.dart run the same cases. */
export function computerOwnerLine({ temporary = false, mine = true, manage = true, owner = '', sharedWith = 0 }) {
  if (temporary) return t('computersHelpSessionFor', { owner });
  if (!mine && !manage) return t('hostSharedBy', { owner });
  if (!mine) return t('hostBelongsTo', { owner });
  return sharedWith > 0 ? t('computersSharedWithPeople', { count: sharedWith }) : null;
}

/** The same for a saved host: who shared it ([sharedBy], someone else's),
 *  or who one's own is shared with (everyone, or [people] people);
 *  [sharedOut] alone (an older server, which doesn't say with whom) is
 *  Shared. */
export function hostOwnerLine({ sharedBy = null, everyone = false, people = 0, sharedOut = false }) {
  if (sharedBy) return t('hostSharedBy', { owner: sharedBy });
  if (everyone) return t('computersSharedWithEveryone');
  if (people > 0) return t('computersSharedWithPeople', { count: people });
  return sharedOut ? t('hostShared') : null;
}
