import '../../../l10n/l10n.dart';

/// Single sign-on providers (Server > Sign-In): the Provider choices for a
/// new one, and how a provider's row sums it up. The web console's rules,
/// rule for rule (web/src/lib/sso.js), held to the same cases
/// (design/sso-cases.json).

/// What each usually looks like, so an address isn't made up from nothing:
/// (name, example issuer).
const List<(String, String)> ssoPresets = <(String, String)>[
  ('Authelia', 'https://auth.example.com'),
  ('Authentik', 'https://authentik.example.com/application/o/periscope/'),
  ('Auth0', 'https://YOUR-TENANT.auth0.com/'),
  ('Google', 'https://accounts.google.com'),
  ('Keycloak', 'https://keycloak.example.com/realms/YOUR-REALM'),
  ('Pocket ID', 'https://pocket-id.example.com'),
  ('Another', 'https://'),
];

/// The preset that means none of the others.
const String ssoPresetOther = 'Another';

/// The example issuer address for [preset] ("https://" when none).
String ssoPresetExample(String preset) {
  for (final (name, example) in ssoPresets) {
    if (name == preset) return example;
  }
  return 'https://';
}

/// The name after [preset] is chosen: the button says the provider's name,
/// until it's been changed.
String ssoNameAfterPick(String name, String preset) {
  if (ssoPresets.any((p) => p.$1 == name) || name.trim().isEmpty) {
    return preset == ssoPresetOther ? '' : preset;
  }
  return name;
}

/// A provider's row: how people are linked, and what else it does.
String ssoSummary(AppLocalizations l, Map<String, Object?> p) {
  final claim = p['admin_claim'] as String? ?? '';
  return <String>[
    p['link_by_email'] == true ? l.adminSsoLinksByEmail : l.adminSsoLinkedByHand,
    if (p['auto_register'] == true) l.adminSsoAddsPeople,
    if (claim.isNotEmpty) l.adminSsoAdminsBy(claim),
  ].join(' · ');
}
