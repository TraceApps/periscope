import '../../l10n/l10n.dart';
import 'keyboard_layouts.dart';

/// A keyboard layout's name, as people know it.
String layoutName(RemoteLayout layout, AppLocalizations l) => switch (layout) {
  RemoteLayout.us => l.layoutUs,
  RemoteLayout.uk => l.layoutUk,
  RemoteLayout.german => l.layoutGerman,
  RemoteLayout.swissGerman => l.layoutSwissGerman,
  RemoteLayout.french => l.layoutFrench,
  RemoteLayout.spanish => l.layoutSpanish,
  RemoteLayout.italian => l.layoutItalian,
  RemoteLayout.portuguese => l.layoutPortuguese,
  RemoteLayout.swedish => l.layoutSwedish,
  RemoteLayout.norwegian => l.layoutNorwegian,
  RemoteLayout.danish => l.layoutDanish,
};

/// Every layout, named, for a menu.
Map<RemoteLayout, String> layoutOptions(AppLocalizations l) =>
    <RemoteLayout, String>{
      for (final layout in RemoteLayout.values) layout: layoutName(layout, l),
    };
