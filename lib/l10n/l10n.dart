import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/widgets.dart';

import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart';

/// The app's resolved locale, set from MaterialApp's builder, so code with no
/// BuildContext can still translate through [tr].
Locale? activeLocale;

/// Translations without a BuildContext, for services and background work.
/// Widgets use [L10nContext.l10n] instead.
AppLocalizations get tr {
  final want = activeLocale ?? PlatformDispatcher.instance.locale;
  final supported = AppLocalizations.supportedLocales;
  final match = supported.firstWhere(
    (l) => l.languageCode == want.languageCode,
    orElse: () => supported.first,
  );
  return lookupAppLocalizations(match);
}

/// [names] as a sentence's list: "Garage Pi", "Garage Pi and Studio PC",
/// "Garage Pi, Studio PC and Media Server" (the web console's andList).
String andList(List<String> names) => switch (names.length) {
  0 => '',
  1 => names.single,
  _ => tr.listAnd(names.sublist(0, names.length - 1).join(', '), names.last),
};

extension L10nContext on BuildContext {
  /// This context's translations: `context.l10n.someKey`.
  AppLocalizations get l10n => AppLocalizations.of(this);
}
