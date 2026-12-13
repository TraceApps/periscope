import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';

import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../../server/manage/manage_common.dart';
import '../together_logic.dart';
import '../together_words.dart';

/// Together's pieces in a session (next4-design.html, section 4): the faces
/// in the bar, Watching, the people sheet, the ask card and the others'
/// named pointers. The browser viewer draws the same.

/// A person's round face: their initial on their color, a green dot while
/// they're using the mouse or keyboard, an accent ring while in control.
class TogetherAvatar extends StatelessWidget {
  const TogetherAvatar({
    required this.initial,
    required this.color,
    this.size = 24,
    this.ring,
    this.control = false,
    this.active = false,
    this.activeTip,
    super.key,
  });

  final String initial;
  final Color color;
  final double size;

  /// Around it, to part it from the faces it overlaps (the bar's color).
  final Color? ring;
  final bool control;
  final bool active;
  final String? activeTip;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final big = size >= 32;
    // As the browser viewer's .face: one size whoever's in control, the
    // letter 11 (15 on a big face) at 600.
    final dot = big ? 10.0 : 8.0;
    Widget face = SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
          // In control: an accent ring inside the face, a dark gap inside
          // that, so it shows whatever their color.
          if (control) ...<Widget>[
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: c.canvas, width: big ? 2 : 1.5),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: c.accent, width: 2),
                ),
              ),
            ),
          ],
          Text(
            initial,
            style: TextStyle(
              fontSize: big ? 15 : 11,
              height: 1,
              fontWeight: FontWeight.w600,
              color: togetherInk(color),
            ),
          ),
        ],
      ),
    );
    if (ring != null) {
      face = Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: ring, shape: BoxShape.circle),
        child: face,
      );
    }
    if (!active) return face;
    // The green dot, out past the face's corner by its own ring.
    final dotView = Container(
      width: dot + 4,
      height: dot + 4,
      decoration: BoxDecoration(
        color: c.reachable,
        shape: BoxShape.circle,
        border: Border.all(color: ring ?? c.surfaceRaised, width: 2),
      ),
    );
    final out = ring == null ? -4.0 : -2.0;
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        face,
        Positioned(
          right: out,
          bottom: out,
          child: activeTip == null
              ? dotView
              : Tooltip(message: activeTip, child: dotView),
        ),
      ],
    );
  }
}

/// The faces in the session bar, overlapping: whoever's in control first,
/// "+N" for more. A tap opens the people sheet.
class TogetherFaces extends StatelessWidget {
  const TogetherFaces({
    required this.people,
    required this.onTap,
    this.buttonKey,
    super.key,
  });

  final TogetherPeople? people;
  final VoidCallback onTap;
  final Key? buttonKey;

  static const double size = 24;
  // Each face 18 past the last, as the browser viewer's (-6 px apart, with
  // the 2 px cut-out ring each side).
  static const double overlap = 10;

  @override
  Widget build(BuildContext context) {
    final f = togetherFaces(people);
    if (f.faces.isEmpty) return const SizedBox.shrink();
    final c = PsColors.of(context);
    final l = context.l10n;
    // The bar's own color, so each face is cut out of the one under it.
    final ring = Color.alphaBlend(
      c.surfaceRaised.withValues(alpha: 0.82),
      c.surround,
    );
    final pieces = <Widget>[
      for (final face in f.faces)
        TogetherAvatar(
          initial: face.initial,
          color: togetherColor(face.color),
          ring: ring,
          control: face.control,
          active: face.active,
        ),
      if (f.more > 0)
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: ring, shape: BoxShape.circle),
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.surfaceHigh,
              shape: BoxShape.circle,
            ),
            child: Text(
              '+${f.more}',
              style: TextStyle(
                fontSize: 10,
                height: 1,
                fontWeight: FontWeight.w600,
                color: c.textSecondary,
              ),
            ),
          ),
        ),
    ];
    const step = size + 4 - overlap;
    return Semantics(
      button: true,
      label: '${l.togetherPeople}, ${l.togetherCount(f.count)}',
      excludeSemantics: true,
      child: Tooltip(
        message: l.togetherPeople,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: buttonKey ?? const ValueKey<String>('together-faces'),
            borderRadius: BorderRadius.circular(Tk.radius),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: SizedBox(
                width: step * (pieces.length - 1) + size + 4,
                height: size + 4,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    // The first on top, as the design stacks them.
                    for (var i = pieces.length - 1; i >= 0; i--)
                      Positioned(left: step * i, top: 0, child: pieces[i]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Watching", in the bar while someone else is in control (or nobody):
/// why in its tip; a tap opens the people sheet (to ask for control).
class WatchingChip extends StatelessWidget {
  const WatchingChip({required this.why, this.onTap, super.key});

  final String why;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    // A phone's bar has room for the icon only (the tip says the rest).
    final narrow = MediaQuery.sizeOf(context).width < 520;
    return Tooltip(
      message: why,
      child: Material(
        key: const ValueKey<String>('together-watching'),
        color: c.surfaceHigh,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: narrow
                ? const EdgeInsets.all(5)
                : const EdgeInsets.fromLTRB(8, 4, 10, 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  PsIcons.eye,
                  size: 14,
                  color: c.textSecondary,
                  semanticLabel: narrow ? l.togetherWatching : null,
                ),
                if (!narrow) ...<Widget>[
                  const SizedBox(width: 6),
                  Text(
                    l.togetherWatching,
                    style: TextStyle(
                      fontSize: 12,
                      height: 16 / 12,
                      fontWeight: FontWeight.w600,
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hand Over, asked first (Cancel, then Hand Over): [name] gets control
/// and keeps helping, and this helper leaves [host].
Future<bool> confirmHandOver(
  BuildContext context, {
  required String name,
  required String host,
}) {
  final l = context.l10n;
  return confirmAction(
    context,
    title: l.togetherHandOverTitle(name),
    body: l.togetherHandOverBody(name, host),
    action: l.togetherHandOver,
    danger: false,
    // Not destructive: Hand Over is focused, as the browser viewer's.
    focusAction: true,
  );
}

/// Who's on the computer and what this viewer may do there: one row each
/// (togetherRows), then Invite (Invite a Helper in a help session).
class TogetherPeoplePanel extends StatelessWidget {
  const TogetherPeoplePanel({
    required this.host,
    required this.people,
    required this.onAction,
    this.invite = TogetherInvite.hidden,
    this.onInvite,
    super.key,
  });

  final String host;
  final TogetherPeople? people;

  /// 'ask', 'take', 'release', 'give', 'hand' or 'remove', on
  /// [TogetherPerson].
  final void Function(String action, TogetherPerson person) onAction;
  final TogetherInvite invite;
  final VoidCallback? onInvite;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final rows = togetherRows(people);
    final help = people?.help ?? false;
    final none = help ? l.togetherInviteHelperNone : l.togetherInviteNone(host);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s4, Tk.s2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Expanded(
                child: Text(
                  l.togetherOn(host),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    height: 22 / 16,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: Tk.s3),
              Text(
                l.togetherCount(rows.length),
                style: TextStyle(
                  fontSize: 13,
                  height: 18 / 13,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: <Widget>[for (final r in rows) _row(context, r)],
          ),
        ),
        if (invite != TogetherInvite.hidden) ...<Widget>[
          Divider(height: 1, thickness: 1, color: c.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s4, Tk.s3),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Tooltip(
                message: invite == TogetherInvite.none ? none : '',
                child: OutlinedButton.icon(
                  key: const ValueKey<String>('together-invite'),
                  onPressed: invite == TogetherInvite.make ? onInvite : null,
                  icon: const Icon(PsIcons.userPlus, size: 18),
                  label: Text(help ? l.togetherInviteHelper : l.togetherInvite),
                ),
              ),
            ),
          ),
          // Why it's off, said (a phone has no hover).
          if (invite == TogetherInvite.none)
            Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s4, 0, Tk.s4, Tk.s3),
              child: Text(
                none,
                style: TextStyle(
                  fontSize: 13,
                  height: 18 / 13,
                  color: c.textSecondary,
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _row(BuildContext context, TogetherRow r) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final p = r.person;
    final you = r.label == 'you';
    final inControl = people?.control == p.id;
    final device = p.device?.trim();
    final small = ButtonStyle(
      visualDensity: VisualDensity.compact,
      padding: const WidgetStatePropertyAll<EdgeInsets>(
        EdgeInsets.symmetric(horizontal: 12),
      ),
      minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 32)),
      textStyle: WidgetStatePropertyAll<TextStyle?>(
        Theme.of(context).textTheme.labelLarge
            ?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    final words = r.actions.where((a) => a != 'remove').length;
    // A phone, or two buttons or more (Give Control and Hand Over): the
    // row's buttons under the name, so the name keeps its room.
    final narrow = MediaQuery.sizeOf(context).width < 520 || words > 1;
    final buttons = <Widget>[
      for (final a in r.actions.where((a) => a != 'remove'))
        switch (a) {
          'ask' => OutlinedButton(
            key: ValueKey<String>('together-ask-${p.id}'),
            style: small,
            onPressed: () => onAction('ask', p),
            child: Text(l.togetherAskForControl),
          ),
          'asked' => OutlinedButton(
            key: ValueKey<String>('together-asked-${p.id}'),
            style: small,
            onPressed: null,
            child: Text(l.togetherAsked),
          ),
          'take' => OutlinedButton(
            key: ValueKey<String>('together-take-${p.id}'),
            style: small,
            onPressed: () => onAction('take', p),
            child: Text(l.togetherTakeControl),
          ),
          'release' => OutlinedButton(
            key: ValueKey<String>('together-release-${p.id}'),
            style: small,
            onPressed: () => onAction('release', p),
            child: Text(l.togetherStopControlling),
          ),
          'give' => OutlinedButton(
            key: ValueKey<String>('together-give-${p.id}'),
            style: small,
            onPressed: () => onAction('give', p),
            child: Text(l.togetherGiveControl),
          ),
          'hand' => OutlinedButton(
            key: ValueKey<String>('together-hand-${p.id}'),
            style: small,
            onPressed: () => onAction('hand', p),
            child: Text(l.togetherHandOver),
          ),
          _ => const SizedBox.shrink(),
        },
    ];
    final remove = r.actions.contains('remove')
        ? IconButton(
            key: ValueKey<String>('together-remove-${p.id}'),
            tooltip: l.togetherRemove,
            visualDensity: VisualDensity.compact,
            color: c.textSecondary,
            hoverColor: c.dangerMuted,
            icon: const Icon(PsIcons.userMinus, size: 18),
            onPressed: () => onAction('remove', p),
          )
        : null;
    return Padding(
      key: ValueKey<String>('together-row-${p.id}'),
      padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: 6),
      child: Row(
        children: <Widget>[
          TogetherAvatar(
            initial: togetherInitial(p.name),
            color: togetherColor(p.color),
            size: 36,
            control: inControl,
            active: p.active,
            activeTip: l.togetherActive,
          ),
          const SizedBox(width: Tk.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        togetherName(l, p.name),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 20 / 15,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    if (you) ...<Widget>[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceHigh,
                          borderRadius: BorderRadius.circular(Tk.radiusSm),
                        ),
                        child: Text(
                          l.togetherYou,
                          style: TextStyle(
                            fontSize: 11,
                            height: 16 / 11,
                            fontWeight: FontWeight.w600,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(
                        text: inControl
                            ? l.togetherInControl
                            : l.togetherWatching,
                        style: TextStyle(
                          color: inControl ? c.accent : c.textSecondary,
                          fontWeight: inControl
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (device != null && device.isNotEmpty)
                        TextSpan(text: ', $device'),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 18 / 13,
                    color: c.textFaint,
                  ),
                ),
                if (narrow && buttons.isNotEmpty) ...<Widget>[
                  const SizedBox(height: Tk.s2),
                  Wrap(spacing: Tk.s2, runSpacing: Tk.s2, children: buttons),
                ],
              ],
            ),
          ),
          if (!narrow && buttons.isNotEmpty) ...<Widget>[
            const SizedBox(width: Tk.s2),
            for (final (i, b) in buttons.indexed) ...<Widget>[
              if (i > 0) const SizedBox(width: Tk.s1),
              b,
            ],
          ],
          if (remove != null) ...<Widget>[const SizedBox(width: Tk.s1), remove],
        ],
      ),
    );
  }
}

/// The people sheet on a phone: up from the bottom over a scrim, as the
/// session's More sheet.
class TogetherSheet extends StatelessWidget {
  const TogetherSheet({
    required this.child,
    required this.onClose,
    this.bottomInset = 0,
    super.key,
  });

  final Widget child;
  final VoidCallback onClose;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tk.move;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: motion,
      curve: Tk.ease,
      builder: (context, t, sheet) => Stack(
        children: <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onClose,
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.5 * t)),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: FractionalTranslation(
              translation: Offset(0, 1 - t),
              child: sheet,
            ),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, box) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: box.maxHeight * 0.8),
          child: Material(
            key: const ValueKey<String>('together-sheet'),
            color: c.surfaceRaised,
            shape: RoundedRectangleBorder(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(Tk.radiusLg),
              ),
              side: BorderSide(color: c.borderStrong),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: EdgeInsets.only(bottom: Tk.s2 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: Tk.s2),
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: c.borderStrong,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Flexible(child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The people panel on a wider screen: a card hanging under the faces
/// ([anchor], in the stack's coordinates); a click anywhere else closes it.
class TogetherPopover extends StatelessWidget {
  const TogetherPopover({
    required this.child,
    required this.anchor,
    required this.onClose,
    super.key,
  });

  final Widget child;
  final Rect anchor;
  final VoidCallback onClose;

  static const double width = 360;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tk.quick;
    return LayoutBuilder(
      builder: (context, box) {
        final double left = (anchor.center.dx - width / 2).clamp(
          Tk.s2,
          math.max(Tk.s2, box.maxWidth - width - Tk.s2),
        );
        final top = anchor.bottom + Tk.s2;
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onClose,
              ),
            ),
            Positioned(
              left: left,
              top: top,
              width: width,
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: 1),
                duration: motion,
                curve: Tk.ease,
                builder: (context, t, card) => Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, -6 * (1 - t)),
                    child: card,
                  ),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(160, box.maxHeight - top - Tk.s4),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(Tk.radius),
                      boxShadow: Tk.shadowFor(Brightness.dark, Elevation.md),
                    ),
                    child: Material(
                      key: const ValueKey<String>('together-popover'),
                      color: c.surfaceRaised,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Tk.radius),
                        side: BorderSide(color: c.borderStrong),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: Tk.s1),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Someone asked for control, to the one in control: their face, the ask,
/// Not Now and Give Control. Full width on a phone ([wide] false).
class TogetherAskCard extends StatelessWidget {
  const TogetherAskCard({
    required this.name,
    required this.color,
    required this.onNotNow,
    required this.onGive,
    this.wide = true,
    super.key,
  });

  final String name;
  final Color color;
  final VoidCallback onNotNow;
  final VoidCallback onGive;
  final bool wide;

  /// The widest it gets, as the browser viewer's.
  static const double maxWidth = 520;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final said = l.togetherAsks(name);
    final at = said.indexOf(name);
    final style = TextStyle(
      fontSize: 14,
      height: 20 / 14,
      color: c.textPrimary,
    );
    final words = Text.rich(
      at < 0
          ? TextSpan(text: said)
          : TextSpan(
              children: <InlineSpan>[
                TextSpan(text: said.substring(0, at)),
                TextSpan(
                  text: name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: said.substring(at + name.length)),
              ],
            ),
      style: style,
    );
    final face = TogetherAvatar(
      initial: togetherInitial(name),
      color: color,
      size: 36,
    );
    final notNow = TextButton(
      key: const ValueKey<String>('together-not-now'),
      onPressed: onNotNow,
      child: Text(l.togetherNotNow),
    );
    final give = FilledButton(
      key: const ValueKey<String>('together-give'),
      onPressed: onGive,
      child: Text(l.togetherGiveControl),
    );
    final card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Tk.radius),
        boxShadow: Tk.shadowFor(Brightness.dark, Elevation.md),
      ),
      child: Material(
        key: const ValueKey<String>('together-ask'),
        color: c.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tk.radius),
          side: BorderSide(color: c.borderStrong),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s3, Tk.s3, Tk.s3, Tk.s3),
          child: wide
              ? ConstrainedBox(
                  // 520 in all, as the browser viewer's #askCard.
                  constraints: const BoxConstraints(
                    maxWidth: maxWidth - 2 * Tk.s3 - 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      face,
                      const SizedBox(width: Tk.s3),
                      Flexible(child: words),
                      const SizedBox(width: Tk.s4),
                      notNow,
                      const SizedBox(width: Tk.s2),
                      give,
                    ],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        face,
                        const SizedBox(width: Tk.s3),
                        Expanded(child: words),
                      ],
                    ),
                    const SizedBox(height: Tk.s2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        notNow,
                        const SizedBox(width: Tk.s2),
                        give,
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
    // It arrives as a dialog does (psDialogTransition: up 12 and from 98%
    // as it fades in, over Tk.move), at once with motion turned down.
    if (MediaQuery.disableAnimationsOf(context)) return card;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Tk.move,
      curve: Tk.ease,
      builder: (context, t, child) => Opacity(
        key: const ValueKey<String>('together-ask-motion'),
        opacity: t.clamp(0, 1),
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: Transform.scale(scale: 0.98 + 0.02 * t, child: child),
        ),
      ),
      child: card,
    );
  }
}

/// The others' named pointers over the picture (laid over it as the Draw
/// layer is): an arrow in their color with their name below and right of
/// its tip, or the name only for whoever's in control (the computer's own
/// pointer is theirs); each fades once still for 5 s.
class TogetherPointersView extends StatefulWidget {
  const TogetherPointersView({required this.pointers, this.now, super.key});

  final List<
    ({int id, String name, Color color, double x, double y, int at, bool arrow})
  >
  pointers;

  /// The clock (ms), for tests.
  final int Function()? now;

  @override
  State<TogetherPointersView> createState() => _TogetherPointersViewState();
}

class _TogetherPointersViewState extends State<TogetherPointersView>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => _tick());

  int _now() => widget.now?.call() ?? DateTime.now().millisecondsSinceEpoch;

  /// Keeps redrawing while one is still to fade.
  void _tick() {
    final now = _now();
    final fading = widget.pointers.any(
      (p) => togetherPointerAlpha(p.at, now) > 0,
    );
    if (mounted) setState(() {});
    if (!fading) _ticker.stop();
  }

  void _follow() {
    if (widget.now != null) return;
    if (widget.pointers.isNotEmpty && !_ticker.isActive) _ticker.start();
  }

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(TogetherPointersView old) {
    super.didUpdateWidget(old);
    _follow();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = _now();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          key: const ValueKey<String>('together-pointers'),
          painter: _PointersPainter(
            <(String, Color, double, double, double, bool)>[
              for (final p in widget.pointers)
                if (togetherPointerAlpha(p.at, now) case final a when a > 0)
                  (p.name, p.color, p.x, p.y, a, p.arrow),
            ],
            Directionality.of(context),
            DefaultTextStyle.of(context).style,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _PointersPainter extends CustomPainter {
  _PointersPainter(this.list, this.dir, this.base);

  final List<(String, Color, double, double, double, bool)> list;
  final TextDirection dir;

  /// The app's type, for the names.
  final TextStyle base;

  static const Color _edge = Color(0xFF14161A);

  @override
  void paint(Canvas canvas, Size size) {
    for (final (name, color, fx, fy, alpha, arrow) in list) {
      final tip = Offset(fx * size.width, fy * size.height);
      if (arrow) {
        // The design's arrow (M4 3 l7 17 2-7 7-2z), from its tip, as the
        // agent draws it at the computer.
        const k = 1.1;
        final path = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(tip.dx + 7 * k, tip.dy + 17 * k)
          ..lineTo(tip.dx + 9 * k, tip.dy + 10 * k)
          ..lineTo(tip.dx + 16 * k, tip.dy + 8 * k)
          ..close();
        canvas.drawShadow(path, Colors.black, 2, false);
        canvas.drawPath(path, Paint()..color = color.withValues(alpha: alpha));
        canvas.drawPath(
          path,
          Paint()
            ..color = _edge.withValues(alpha: alpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..strokeJoin = StrokeJoin.round,
        );
      }
      final ink = togetherInk(color);
      final text = TextPainter(
        text: TextSpan(
          text: name,
          style: base.copyWith(
            fontSize: 12,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: ink.withValues(alpha: alpha),
            decoration: TextDecoration.none,
            letterSpacing: 0,
          ),
        ),
        textDirection: dir,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 180);
      final at = tip + (arrow ? const Offset(14, 18) : const Offset(16, 22));
      final tag = RRect.fromRectAndRadius(
        Rect.fromLTWH(at.dx, at.dy, text.width + 14, 20),
        const Radius.circular(10),
      );
      canvas.drawRRect(
        tag.shift(const Offset(0, 1)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.35 * alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
      canvas.drawRRect(tag, Paint()..color = color.withValues(alpha: alpha));
      text.paint(canvas, Offset(at.dx + 7, at.dy + (20 - text.height) / 2));
    }
  }

  @override
  bool shouldRepaint(_PointersPainter old) => true;
}
