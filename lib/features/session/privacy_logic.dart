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
  'control' => 'privacyWhyControl',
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
      'away' => 'privacyEndedAway',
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
      'privacyWhyControl' => l.privacyWhyControl,
      'privacyOn' => l.privacyOn(host),
      'privacyOff' => l.privacyOff(host),
      'privacyEndedThere' => l.privacyEndedThere,
      'privacyEndedAway' => l.privacyEndedAway(host),
      'privacyShowing' => l.privacyShowing,
      _ => l.privacyWhyOther(host),
    };

/// Privacy Mode as this viewer knows it: [on] there, as the agent last
/// said, and [was] on before a reconnect the agent hasn't said anything
/// since (design/privacy-cases.json, steps).
typedef PrivacyNow = ({bool on, bool was});

const PrivacyNow privacyNone = (on: false, was: false);

/// The agent said [state] ([why]): what's known now, and the notice's ARB
/// key (null for none). The first answer after a reconnect is heard as if
/// it were still on, so one that carries on isn't said again.
({PrivacyNow now, String? notice}) privacyHeard(
  PrivacyNow s,
  String state,
  String? why,
) {
  final on = switch (state) {
    'on' || 'showing' || 'covered' => true,
    'off' || 'taken' || 'away' || 'refused' => false,
    _ => s.on,
  };
  return (
    now: (on: on, was: false),
    notice: privacyNoticeKey(state, why, s.on || s.was),
  );
}

/// The connection dropped and a new one is made: shown off until the agent
/// says, remembering it was on.
PrivacyNow privacyReconnect(PrivacyNow s) => (on: false, was: s.on || s.was);

/// The person turned it on or off: what's said next is about that.
PrivacyNow privacyAsked(PrivacyNow s) => (on: s.on, was: false);

/// The name the first-time confirm says: the one the computer's page shows
/// for this viewer (About.privacy_name), "Someone" for none, as the page.
String privacyConfirmName(String? pageName) {
  final n = pageName?.trim() ?? '';
  return n.isEmpty ? 'Someone' : n;
}

/// Why not, in words.
String privacyWhyText(AppLocalizations l, String? why, String host) =>
    privacyText(l, privacyWhyKey(why), host);
