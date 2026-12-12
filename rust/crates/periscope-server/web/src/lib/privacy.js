// Privacy Mode: whether More offers it, whether it can be picked, and why
// not, and what's said when the agent answers. The same rules as the
// browser viewer's <privacy-logic> block and the app's privacy_logic.dart
// (design/privacy-cases.json, tests/privacy.test.mjs). The agent decides
// (About.privacy, About.privacy_why); this only words it.

/** More's Privacy Mode row: { show, enabled, checked, why }. */
export function privacyMenu(i) {
  const a = i.about || {};
  const none = { show: false, enabled: false, checked: false, why: null };
  if (!i.agent || i.phone) return none;
  // On: always there to turn off, watching only too.
  if (i.on) return { show: true, enabled: true, checked: true, why: null };
  if (i.viewOnly) return none;
  if (a.privacy === true) return { show: true, enabled: true, checked: false, why: null };
  if (a.privacy_why) return { show: true, enabled: false, checked: false, why: a.privacy_why };
  // An agent from before Privacy Mode, to one it lets block the keyboard
  // and mouse (its owner or an admin, as the service).
  if (a.block_input === true) return { show: true, enabled: false, checked: false, why: a.id === 'windows' ? 'update' : 'linux' };
  return none;
}

const WHY = {
  windows: 'privacyWhyWindows', service: 'privacyWhyService', linux: 'privacyWhyLinux', other: 'privacyWhyOther', off: 'privacyWhyOff',
  rights: 'privacyWhyRights', layer: 'privacyWhyLayer', input: 'privacyWhyInput', update: 'privacyWhyUpdate',
};

/** The words for why not (a key of the app's strings); any word unknown is other. */
export function privacyWhyKey(why) {
  return Object.hasOwn(WHY, why ?? '') ? WHY[why] : 'privacyWhyOther';
}

/** What's said as the agent answers ([state] from its "K" line), or null. */
export function privacyNoticeKey(state, why, wasOn) {
  switch (state) {
    case 'on': return wasOn ? null : 'privacyOn';
    case 'off': return wasOn ? 'privacyOff' : null;
    case 'taken': return 'privacyEndedThere';
    case 'showing': return 'privacyShowing';
    case 'refused': return privacyWhyKey(why);
    default: return null;
  }
}

/** The agent's "K" line as { state, why }, or null. */
export function privacyParse(line) {
  const p = line.split(' ');
  if (p[0] !== 'K') return null;
  if (p[1] === '1') return { state: 'on', why: null };
  if (p[1] === '0') return { state: 'off', why: null };
  if (p[1] === 't') return { state: 'taken', why: null };
  if (p[1] === 's') return { state: p[2] === '1' ? 'showing' : 'covered', why: null };
  if (p[1] === 'x') return { state: 'refused', why: p[2] || 'other' };
  return null;
}
