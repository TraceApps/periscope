import '../../l10n/l10n.dart';
import '../files/downloads.dart';

/// More's Remote Printing row, as the browser viewer's (`<print-logic>`,
/// design/print-cases.json): shown, offered, and why not.
class PrintMenu {
  const PrintMenu(this.show, this.enabled, this.why);
  final bool show, enabled;

  /// 'update' (the agent's from before Remote Printing), or the agent's
  /// why: 'off', 'setup', 'cups', 'service', 'other'.
  final String? why;

  @override
  bool operator ==(Object other) =>
      other is PrintMenu && other.show == show && other.enabled == enabled && other.why == why;

  @override
  int get hashCode => Object.hash(show, enabled, why);

  @override
  String toString() => 'PrintMenu($show, $enabled, $why)';
}

/// The row from About ([printing]: "on", why not, or null from an agent
/// from before it). Never for a phone, nor until About is heard; hidden
/// for one who may not use files there ('rights'), as Send Files is.
PrintMenu printMenu({
  required bool agent,
  bool phone = false,
  required bool heard,
  String? printing,
}) {
  if (!agent || phone || !heard || printing == 'rights') {
    return const PrintMenu(false, false, null);
  }
  if (printing == 'on') return const PrintMenu(true, true, null);
  if (printing == null) return const PrintMenu(true, false, 'update');
  const known = <String>{'off', 'setup', 'cups', 'service', 'other'};
  return PrintMenu(true, false, known.contains(printing) ? printing : 'other');
}

/// Why More's Remote Printing is off, in words ([why] from [printMenu]).
String printWhyText(AppLocalizations l, String? why, String host) => switch (why) {
  'update' => l.printWhyUpdate(host),
  'off' => l.printWhyOff(host),
  'setup' => l.printWhySetup(host),
  'cups' => l.printWhyCups(host),
  'service' => l.printWhyService(host),
  _ => l.printWhyOther(host),
};

/// A printout's line under its title: its pages (when counted), its size,
/// and how many more wait behind it.
String printedDetail(AppLocalizations l, {int? pages, required int size, int more = 0}) =>
    <String>[
      if (pages != null && pages > 0) l.printedPages(pages),
      formatBytes(size),
      if (more > 0) l.printedMore(more),
    ].join(', ');
