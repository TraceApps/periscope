// Remove Person: what removing someone takes with it, as the server counts
// it (GET /api/people/{id}/removal: {computers, deploy_keys, invites,
// reset_links, share_links}). The app's words, rule for rule
// (lib/features/server/manage/removal.dart), with the same test.
import { t } from './i18n.js';

/** The confirmation's lines: signed out and deleted, then each thing that
 *  becomes yours or stops working (nothing they could use is handed on), leaving out what they have none of.
 *  Without counts (an older server), the general sentence. */
export function removalLines(c) {
  if (!c) return [t('peopleRemoveBody')];
  const n = (k) => Number(c[k] ?? 0) || 0;
  const lines = [t('peopleRemoveSignedOut')];
  if (n('computers')) lines.push(t('peopleRemoveComputers', { count: n('computers') }));
  if (n('deploy_keys')) lines.push(t('peopleRemoveKeys', { count: n('deploy_keys') }));
  if (n('invites')) lines.push(t('peopleRemoveInvites', { count: n('invites') }));
  if (n('reset_links')) lines.push(t('peopleRemoveResets', { count: n('reset_links') }));
  if (n('share_links')) lines.push(t('peopleRemoveLinks', { count: n('share_links') }));
  return lines;
}
