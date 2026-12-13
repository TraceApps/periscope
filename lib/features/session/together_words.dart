// Together in the app's own words and colors: what together_logic.dart
// decides, said with the ARB's words. The browser viewer's is the same
// (viewer.html, beside its <together-logic> block).

import 'package:flutter/painting.dart';

import '../../l10n/l10n.dart';
import 'together_logic.dart';

/// The agent's Busy flags from what it said with "busy" (who, then words):
/// 1 this device's other session ("same"), 2 wait for room ("locked"), 4
/// may join ("joinable"), 8 may take over ("manage"), 16 a phone or browser
/// being helped, one helper at a time ("one"); see togetherInUse.
int togetherBusyFlags(List<String> said) {
  final words = said.skip(1).toSet();
  return (words.contains('same') ? 1 : 0) |
      (words.contains('locked') ? 2 : 0) |
      (words.contains('joinable') ? 4 : 0) |
      (words.contains('manage') ? 8 : 0) |
      (words.contains('one') ? 16 : 0);
}

/// A notice's (or Watching's why's) ARB [key] with its [args], in words.
String togetherText(AppLocalizations l, String key, Map<String, String> args) {
  String a(String k) => args[k] ?? '';
  return switch (key) {
    'togetherJoined' => l.togetherJoined(a('who')),
    'togetherLeft' => l.togetherLeft(a('who')),
    'togetherLeftNobody' => l.togetherLeftNobody(a('who')),
    'togetherGivenYou' => l.togetherGivenYou(a('by')),
    'togetherGivenAway' => l.togetherGivenAway(a('who')),
    'togetherGiven' => l.togetherGiven(a('by'), a('who')),
    'togetherTakenYou' => l.togetherTakenYou,
    'togetherTakenFromYou' => l.togetherTakenFromYou(a('who')),
    'togetherTaken' => l.togetherTaken(a('who')),
    'togetherReleasedYou' => l.togetherReleasedYou,
    'togetherReleased' => l.togetherReleased(a('who')),
    'togetherDeclined' => l.togetherDeclined(a('by')),
    'togetherUnanswered' => l.togetherUnanswered,
    'togetherRemoved' => l.togetherRemoved(a('by'), a('who')),
    'togetherLocalMouse' => l.togetherLocalMouse(a('who')),
    'togetherLocalKeyboard' => l.togetherLocalKeyboard(a('who')),
    'togetherWatchingWhy' => l.togetherWatchingWhy(a('name')),
    'togetherWatchingNobody' => l.togetherWatchingNobody,
    _ => '',
  };
}

/// Why this viewer's input doesn't reach the computer (watching), in words;
/// null while it does.
String? togetherWatchingText(AppLocalizations l, TogetherPeople? p) {
  final why = togetherWatchingWhy(p);
  return why == null ? null : togetherText(l, why.key, why.args);
}

/// Several names as one, in the ARB's words.
String togetherNamesText(AppLocalizations l, List<String> names) =>
    togetherNames(names, two: l.togetherNamesTwo, many: l.togetherNamesMany);

/// The notices said now, as several close together come ([pending], the
/// newest last, [now] in ms): what's to be shown, the newest grouped with
/// those just before it ("Sam and Jodie joined"). Keeps [pending] short.
String? togetherNoticeNow(
  AppLocalizations l,
  List<TogetherPending> pending,
  int now,
) {
  pending.removeWhere((n) => now - n.at > togetherGroupMs * 4);
  if (pending.isEmpty) return null;
  final said = togetherGroup(
    pending,
    names: (names) => togetherNamesText(l, names),
  );
  return togetherText(l, said.last.key, said.last.args);
}

/// A person's color ("#rrggbb"; the default blue for anything else).
Color togetherColor(String hex) {
  final v = hex.length == 7 && hex.startsWith('#')
      ? int.tryParse(hex.substring(1), radix: 16)
      : null;
  return Color(0xFF000000 | (v ?? 0x5fb4ff));
}

/// Dark words on the lighter colors, white on the darker, as the agent's
/// name tags at the computer (stage/pointers.rs: 299/587/114 > 150).
Color togetherInk(Color fill) {
  final r = (fill.r * 255).round(), g = (fill.g * 255).round();
  final b = (fill.b * 255).round();
  return r * 299 + g * 587 + b * 114 > 150000
      ? const Color(0xFF14161A)
      : const Color(0xFFFFFFFF);
}

/// A person's name as shown ("Guest" when they have none).
String togetherName(AppLocalizations l, String name) =>
    name.trim().isEmpty ? l.togetherGuest : name.trim();

/// Invite in the people sheet: a link made and copied ([make]: this person
/// manages the server's computer), shown off with why ([none]: a server's
/// computer they don't manage), or not there at all ([hidden]: not through
/// a server). In a help session ([help]) it's Invite a Helper, made by a
/// helper there ([helper]: the agent's "manage" for this viewer), as the
/// browser viewer offers it.
enum TogetherInvite { hidden, none, make }

TogetherInvite togetherInvite({
  required bool fromServer,
  required bool signedIn,
  required bool manage,
  required bool temporary,
  bool help = false,
  bool helper = false,
}) {
  if (!fromServer) return TogetherInvite.hidden;
  if (help) {
    return signedIn && helper ? TogetherInvite.make : TogetherInvite.none;
  }
  return signedIn && manage && !temporary
      ? TogetherInvite.make
      : TogetherInvite.none;
}

/// This viewer's pointer over the picture while watching, sent to the
/// others at 30 a second at most: whether a move at [now] (ms) goes now.
class TogetherPointSender {
  TogetherPointSender({this.everyMs = 33});

  final int everyMs;
  int? _last;
  bool shown = false;

  /// A move at [now]: whether to send it.
  bool move(int now) {
    final last = _last;
    if (last != null && now - last < everyMs) return false;
    _last = now;
    shown = true;
    return true;
  }

  /// Left the picture: whether to say so (once).
  bool gone() {
    if (!shown) return false;
    shown = false;
    _last = null;
    return true;
  }
}

/// Where the others point, and when each last moved (ms): drawn on the
/// picture (see TogetherPointersView).
class TogetherPointer {
  const TogetherPointer(this.x, this.y, this.at);
  final double x;
  final double y;
  final int at;
}

/// The named pointers to draw: everyone's but this viewer's, with their
/// name and color; whoever's in control as a tag only (the computer's own
/// pointer is theirs). None where the computer's picture has them already
/// ([inPicture]) or with one person on.
List<
  ({int id, String name, Color color, double x, double y, int at, bool arrow})
>
togetherPointersShown(
  TogetherPeople? p,
  Map<int, TogetherPointer> at, {
  required bool inPicture,
  String Function(String name)? nameOf,
}) {
  if (p == null || inPicture || p.people.length < 2) return const [];
  return [
    for (final e in at.entries)
      if (e.key != p.you)
        if (p.byId(e.key) case final who?)
          (
            id: who.id,
            name: nameOf?.call(who.name) ?? who.name,
            color: togetherColor(who.color),
            x: e.value.x,
            y: e.value.y,
            at: e.value.at,
            arrow: who.id != p.control,
          ),
  ];
}
