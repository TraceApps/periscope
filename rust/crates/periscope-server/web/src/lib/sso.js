// Single sign-on providers (Server > Sign-In): the Provider choices for a
// new one, and how a provider's row sums it up. The app's rules, rule for
// rule (lib/features/server/manage/sso.dart), held to the same cases
// (design/sso-cases.json).
import { t } from './i18n.js';

// What each usually looks like, so an address isn't made up from nothing.
export const SSO_PRESETS = [
  ['Authelia', 'https://auth.example.com'],
  ['Authentik', 'https://authentik.example.com/application/o/periscope/'],
  ['Auth0', 'https://YOUR-TENANT.auth0.com/'],
  ['Google', 'https://accounts.google.com'],
  ['Keycloak', 'https://keycloak.example.com/realms/YOUR-REALM'],
  ['Pocket ID', 'https://pocket-id.example.com'],
  ['Another', 'https://'],
];

/** The example issuer address for [preset] ("https://" when none). */
export function presetExample(preset) {
  return SSO_PRESETS.find(([n]) => n === preset)?.[1] ?? 'https://';
}

/** The name after [preset] is chosen: the button says the provider's
 *  name, until it's been changed. */
export function nameAfterPick(name, preset) {
  if (SSO_PRESETS.some(([n]) => n === name) || !name.trim()) return preset === 'Another' ? '' : preset;
  return name;
}

/** A provider's row: how people are linked, and what else it does. */
export function ssoSummary(p) {
  return [
    p.link_by_email ? t('adminSsoLinksByEmail') : t('adminSsoLinkedByHand'),
    p.auto_register ? t('adminSsoAddsPeople') : '',
    p.admin_claim ? t('adminSsoAdminsBy', { claim: p.admin_claim }) : '',
  ].filter(Boolean).join(' · ');
}
