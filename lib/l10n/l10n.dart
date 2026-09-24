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

extension L10nContext on BuildContext {
  /// This context's translations: `context.l10n.someKey`.
  AppLocalizations get l10n => AppLocalizations.of(this);
}
