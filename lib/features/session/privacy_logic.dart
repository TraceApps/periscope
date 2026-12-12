// Privacy Mode: whether More offers it, why not, and what's said as the
// agent answers. The same cases as the web console's privacy.js and the
// browser viewer's <privacy-logic> block (design/privacy-cases.json,
// test/privacy_logic_test.dart, web/tests/privacy.test.mjs). The agent
// decides whether this viewer can (About.privacy) and why not
// (About.privacy_why); this only words it.

import '../../l10n/l10n.dart';

/// More's Privacy Mode row: shown, can be picked, checked, and why not (a
/// word, see [privacyWhyKey]).
class PrivacyMenu {
  const PrivacyMenu({
    required this.show,
    required this.enabled,
    required this.checked,
    this.why,
  });

  final bool show;
  final bool enabled;
  final bool checked;
  final String? why;

  static const PrivacyMenu hidden = PrivacyMenu(
    show: false,
    enabled: false,
    checked: false,
  );
}

/// The row for an [agent] session (not a [phone] being helped), watching
/// only or not ([viewOnly]), Privacy Mode [on] now, with the agent's About
/// ([privacy], [privacyWhy], [blockInput], its [osId]).
PrivacyMenu privacyMenu({
  required bool agent,
  required bool phone,
  required bool viewOnly,
  required bool on,
  required bool privacy,
  String? privacyWhy,
  bool blockInput = false,
  String? osId,
}) {
  if (!agent || phone) return PrivacyMenu.hidden;
  // On, it's always there to turn off, watching only too.
  if (on) {
    return const PrivacyMenu(show: true, enabled: true, checked: true);
  }
  if (viewOnly) return PrivacyMenu.hidden;
  if (privacy) {
    return const PrivacyMenu(show: true, enabled: true, checked: false);
  }
  if (privacyWhy != null) {
    return PrivacyMenu(
      show: true,
      enabled: false,
      checked: false,
      why: privacyWhy,
    );
  }
  // An agent from before Privacy Mode, to one it lets block the keyboard
  // and mouse (its owner or an admin, as the service).
  if (blockInput) {
    return PrivacyMenu(
      show: true,
      enabled: false,
      checked: false,
      why: osId == 'windows' ? 'update' : 'linux',
    );
  }
  return PrivacyMenu.hidden;
}

/// The ARB key that says [why] (any word not known is other).
String privacyWhyKey(String? why) => switch (why) {
  'windows' => 'privacyWhyWindows',
  'service' => 'privacyWhyService',
  'linux' => 'privacyWhyLinux',
  'off' => 'privacyWhyOff',
  'rights' => 'privacyWhyRights',
  'layer' => 'privacyWhyLayer',
  'input' => 'privacyWhyInput',
  'update' => 'privacyWhyUpdate',
  _ => 'privacyWhyOther',
};

/// The ARB key of the notice for the agent's answer [state] ("on", "off",
/// "taken", "showing", "covered", "refused" with [why]), Privacy Mode on
/// before it ([wasOn]); null when nothing's said.
String? privacyNoticeKey(String state, String? why, bool wasOn) =>
    switch (state) {
      'on' => wasOn ? null : 'privacyOn',
      'off' => wasOn ? 'privacyOff' : null,
      'taken' => 'privacyEndedThere',
      'showing' => 'privacyShowing',
      'covered' => null,
      'refused' => privacyWhyKey(why),
      _ => null,
    };

/// [key]'s words, for [host].
String privacyText(AppLocalizations l, String key, String host) =>
    switch (key) {
      'privacyWhyWindows' => l.privacyWhyWindows,
      'privacyWhyService' => l.privacyWhyService(host),
      'privacyWhyLinux' => l.privacyWhyLinux,
      'privacyWhyOff' => l.privacyWhyOff,
      'privacyWhyRights' => l.privacyWhyRights,
      'privacyWhyLayer' => l.privacyWhyLayer(host),
      'privacyWhyInput' => l.privacyWhyInput(host),
      'privacyWhyUpdate' => l.privacyWhyUpdate(host),
      'privacyOn' => l.privacyOn(host),
      'privacyOff' => l.privacyOff(host),
      'privacyEndedThere' => l.privacyEndedThere,
      'privacyShowing' => l.privacyShowing,
      _ => l.privacyWhyOther(host),
    };

/// Why not, in words.
String privacyWhyText(AppLocalizations l, String? why, String host) =>
    privacyText(l, privacyWhyKey(why), host);

/// The notice for the agent's answer, or null.
String? privacyNotice(
  AppLocalizations l,
  String state,
  String? why,
  bool wasOn,
  String host,
) {
  final key = privacyNoticeKey(state, why, wasOn);
  return key == null ? null : privacyText(l, key, host);
}
