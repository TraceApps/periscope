import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/place_back.dart';
import '../../l10n/l10n.dart';
import '../theme/ps_icons.g.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import 'spinner.dart';
import 'dialog_motion.dart';

/// The parts every page is made of, the same on every page and the same as
/// the web console's (PageHead.svelte, LoadError.svelte, Empty.svelte,
/// Spinner.svelte): the header (a way back, the title, a muted line under it
/// and the page's main actions), the line that says it's loading, the
/// banner that says it couldn't, and the card that says there's nothing
/// here yet.

/// Where a page is narrow enough that its header's actions are icons: a
/// phone, or a pane that narrow.
const double pageHeaderCompactWidth = 600;

/// One of a page header's actions: labeled on a wide page, an icon with a
/// tooltip on a phone. [primary]: the page's main action, filled.
class PageAction {
  const PageAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.busy = false,
    this.danger = false,
    this.tooltip,
  });

  final IconData icon;
  final String label;

  /// Said on hover where it's more than [label] ("Export Activity" for
  /// Export, as the web's title); [label] otherwise.
  final String? tooltip;

  /// Null while it can't be used.
  final VoidCallback? onPressed;
  final bool primary;

  /// A spinner in place of its icon while it works.
  final bool busy;

  /// It destroys something (Delete): filled in the danger color, as the
  /// web's `button danger`.
  final bool danger;
}

/// The way back from a sub-page, above its title: "← People".
class BackLink extends StatefulWidget {
  const BackLink({required this.label, required this.onTap, super.key});

  final String label;
  final VoidCallback onTap;

  @override
  State<BackLink> createState() => _BackLinkState();
}

class _BackLinkState extends State<BackLink> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final color = _hover ? c.accent : c.textSecondary;
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        button: true,
        label: '${context.l10n.commonBack}: ${widget.label}',
        excludeSemantics: true,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (h) => setState(() => _hover = h),
          borderRadius: BorderRadius.circular(Tk.radiusSm),
          child: ConstrainedBox(
            // A finger's height to tap, without moving the title down.
            constraints: const BoxConstraints(minHeight: 32),
            child: Padding(
              padding: const EdgeInsets.only(right: Tk.s2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(PsIcons.arrowLeft, size: 18, color: color),
                  const SizedBox(width: 6),
                  Text(
                    widget.label,
                    style: TypeRoles.body.style(color, weight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A page's header, as every page has it: a way back where it's a sub-page
/// (or a phone's place under You), the title (28, bold), a muted line under
/// it, and the page's main actions on the right, labeled where there's room
/// and icons where there isn't. [below]: what stays with the header while
/// the page loads or fails (its search and filters).
class PageHeader extends StatelessWidget {
  const PageHeader({
    required this.title,
    this.intro,
    this.introWidget,
    this.actions = const <PageAction>[],
    this.back,
    this.trailing,
    this.below,
    this.leading,
    this.titleTrailing,
    super.key,
  });

  final String title;

  /// Before the title and its line (a person's picture, a computer's system badge).
  final Widget? leading;

  /// Right after the title, on its line (a computer's Rename).
  final Widget? titleTrailing;

  /// The muted line under the title.
  final String? intro;

  /// In place of [intro], where the line is more than words.
  final Widget? introWidget;
  final List<PageAction> actions;

  /// The way back, above the title. Null: on a phone, back to You when this
  /// is one of the places the tabs leave out; nothing elsewhere.
  final BackLink? back;

  /// Anything else on the title's row, after the actions (a menu).
  final Widget? trailing;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final toYou = PlaceBack.of(context);
    final backLink =
        back ??
        (toYou == null ? null : BackLink(label: l.navYou, onTap: toYou));
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < pageHeaderCompactWidth;
        final buttons = <Widget>[
          for (final a in actions) _action(context, a, compact: compact),
          ?trailing,
        ];
        final line =
            introWidget ??
            (intro == null
                ? null
                : Text(intro!, style: TypeRoles.body.style(c.textSecondary)));
        return Padding(
          padding: const EdgeInsets.only(bottom: Tk.s5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (backLink != null) ...<Widget>[
                backLink,
                const SizedBox(height: Tk.s3),
              ],
              Row(
                // The actions at the far end, whatever room the title
                // leaves (a loose Flexible otherwise sits mid-row).
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: leading == null
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.center,
                children: <Widget>[
                  if (leading case final leading?) ...<Widget>[
                    leading,
                    const SizedBox(width: Tk.s4),
                  ],
                  Expanded(
                    // A phone: the title takes what the icons leave, so
                    // "Computers" isn't broken over two lines.
                    flex: compact ? 1 : 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  title,
                                  style: TypeRoles.page.style(c.textPrimary),
                                ),
                              ),
                            ),
                            ?titleTrailing,
                          ],
                        ),
                        if (line != null) ...<Widget>[
                          const SizedBox(height: 6),
                          line,
                        ],
                      ],
                    ),
                  ),
                  if (buttons.isNotEmpty) ...<Widget>[
                    const SizedBox(width: Tk.s4),
                    // Level with the title's line on a phone, where they're
                    // icons; with the intro's on a wide page, as the web's.
                    Flexible(
                      flex: compact ? 0 : 3,
                      // Wide: the room they have, so they sit at its end.
                      fit: compact ? FlexFit.loose : FlexFit.tight,
                      child: Padding(
                        padding: EdgeInsets.only(
                          bottom: compact && line != null && leading == null ? 22 : 0,
                        ),
                        // Where they don't all fit beside the title, they
                        // wrap onto a second line, as the web's do.
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          spacing: compact ? Tk.s1 : Tk.s2,
                          runSpacing: Tk.s2,
                          children: buttons,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (below case final below?) ...<Widget>[
                const SizedBox(height: Tk.s4),
                below,
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _action(BuildContext context, PageAction a, {required bool compact}) {
    final c = PsColors.of(context);
    final icon = a.busy
        ? SizedBox(
            width: 18,
            height: 18,
            child: PsSpinner(
              strokeWidth: 2,
              color: a.danger ? c.onDanger : a.primary ? c.onAccent : c.textSecondary,
            ),
          )
        : Icon(a.icon, size: compact ? 22 : 18);
    if (compact) {
      return a.primary || a.danger
          ? IconButton.filled(
              tooltip: a.tooltip ?? a.label,
              onPressed: a.onPressed,
              style: IconButton.styleFrom(
                backgroundColor: a.danger ? c.danger : c.accentFill,
                foregroundColor: a.danger ? c.onDanger : c.onAccent,
              ),
              icon: icon,
            )
          : IconButton(
              tooltip: a.tooltip ?? a.label,
              onPressed: a.onPressed,
              icon: icon,
            );
    }
    final button = a.primary || a.danger
        ? FilledButton.icon(
            style: a.danger ? dangerButtonStyle(context) : null,
            onPressed: a.onPressed,
            icon: icon,
            label: Text(a.label),
          )
        : OutlinedButton.icon(
            onPressed: a.onPressed,
            icon: icon,
            label: Text(a.label),
          );
    return a.tooltip == null
        ? button
        : Tooltip(message: a.tooltip, child: button);
  }
}

/// The room around a page's content: more on a wide window, a phone's
/// gutters on a phone, and the status bar's height on top where the page
/// has no app bar.
EdgeInsets pagePadding(
  BuildContext context,
  double width, {
  double bottom = Tk.s7,
}) {
  final wide = width >= 640;
  final top = MediaQuery.paddingOf(context).top;
  return EdgeInsets.fromLTRB(
    wide ? Tk.s6 : Tk.s4,
    top + (wide ? Tk.s5 : Tk.s4),
    wide ? Tk.s6 : Tk.s4,
    bottom,
  );
}

/// A page's content while it loads: the accent spinner and "Loading…", in
/// place of the content only (the header and filters stay).
class PageLoading extends StatelessWidget {
  const PageLoading({this.label, super.key});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Tk.s2),
        child: Row(
          children: <Widget>[
            const SizedBox(
              width: 20,
              height: 20,
              child: PsSpinner(strokeWidth: 2.5),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label ?? context.l10n.commonLoading,
                style: TypeRoles.body.style(c.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Nothing here yet, as a card: an icon in a tile, what it means, and the
/// way forward where there is one ("Go to Computers"). [compact]: a
/// smaller one, inside a section of a page.
class EmptyCard extends StatelessWidget {
  const EmptyCard({
    required this.icon,
    required this.title,
    this.body,
    this.actions = const <Widget>[],
    this.compact = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? body;

  /// Its buttons: the way forward first.
  final List<Widget> actions;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final tile = compact ? 40.0 : 48.0;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: Tk.s5,
        vertical: compact ? Tk.s5 : Tk.s6,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: Column(
        children: <Widget>[
          Container(
            width: tile,
            height: tile,
            decoration: BoxDecoration(
              color: c.surfaceHigh,
              borderRadius: BorderRadius.circular(Tk.radius),
            ),
            child: Icon(icon, size: compact ? 20 : 24, color: c.textSecondary),
          ),
          const SizedBox(height: Tk.s3),
          Text(
            title,
            textAlign: TextAlign.center,
            style: (compact ? TypeRoles.body : TypeRoles.name).style(
              c.textPrimary,
              weight: FontWeight.w600,
            ),
          ),
          if (body case final body?) ...<Widget>[
            const SizedBox(height: Tk.s1),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Text(
                body,
                textAlign: TextAlign.center,
                style: TypeRoles.body.style(c.textSecondary),
              ),
            ),
          ],
          if (actions.isNotEmpty) ...<Widget>[
            const SizedBox(height: Tk.s4),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: Tk.s3,
              runSpacing: Tk.s2,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }
}

/// A dialog's title with its X, as every dialog on the web console has
/// (not one with its own Close, the wake dialog's). Pops the dialog with
/// null, as Escape does. Use as an AlertDialog's title.
class DialogTitle extends StatelessWidget {
  const DialogTitle(this.text, {this.onClose, super.key});

  final String text;

  /// In place of popping the dialog (one that asks first).
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    // Without the app's theme (a test, an early prompt): Material's.
    final muted =
        Theme.of(context).extension<PsColors>()?.textSecondary ??
        Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(text),
          ),
        ),
        const SizedBox(width: Tk.s2),
        Transform.translate(
          offset: const Offset(Tk.s2, -2),
          child: IconButton(
            // Material's own word, so a dialog shown where the app's
            // strings aren't (a test, an early prompt) still has it.
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            icon: Icon(PsIcons.x, color: muted),
            visualDensity: VisualDensity.compact,
            onPressed: onClose ?? () => Navigator.of(context).maybePop(),
          ),
        ),
      ],
    );
  }
}

/// A text field's name above it, as the web console's fields have it: the
/// label (13, semibold), then the field. One field style everywhere.
/// The label is read with the field, as its name.
class LabeledField extends StatelessWidget {
  const LabeledField({
    required this.label,
    required this.child,
    this.trailing,
    super.key,
  });

  final String label;
  final Widget child;

  /// On the label's line, at the end (a "Show" toggle, a count).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final color =
        Theme.of(context).extension<PsColors>()?.textPrimary ??
        Theme.of(context).colorScheme.onSurface;
    final text = Text(
      label,
      style: TypeRoles.meta.style(color, weight: FontWeight.w600),
    );
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (trailing == null)
            text
          else
            Row(
              children: <Widget>[
                Expanded(child: text),
                trailing!,
              ],
            ),
          const SizedBox(height: Tk.s2),
          child,
        ],
      ),
    );
  }
}

/// Copy, as a quiet text button (one primary button per view): copies
/// [value], says so, and shows a check for a moment.
class CopyButton extends StatefulWidget {
  const CopyButton({required this.value, this.label, this.onCopied, super.key});

  final String value;

  /// In place of "Copy".
  final String? label;

  /// After it's copied (to say so, as a toast).
  final VoidCallback? onCopied;

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.value));
    widget.onCopied?.call();
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return TextButton.icon(
      onPressed: _copy,
      icon: Icon(_copied ? PsIcons.checkCircle : PsIcons.copy, size: 18),
      label: Text(
        _copied ? l.wakeDetailsCopied : (widget.label ?? l.manageCopy),
      ),
    );
  }
}

/// One of a chooser's choices: what it is and a line on what it does.
class ChooserOption<T> {
  const ChooserOption({
    required this.icon,
    required this.title,
    required this.value,
    this.body,
  });

  final IconData icon;
  final String title;
  final String? body;
  final T value;
}

/// A choice of what to do next (Add: a computer, a host, an import), as the
/// web console's: a dialog in the middle of a wide window, a sheet from the
/// bottom of a phone (a bottom sheet across a desk-sized window is a phone's
/// pattern). Null if it's dismissed.
Future<T?> showChooser<T>(
  BuildContext context, {
  required String title,
  required List<ChooserOption<T>> options,
}) {
  Widget rows(BuildContext ctx) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (final o in options)
        _ChooserRow(option: o, onTap: () => Navigator.of(ctx).pop(o.value)),
    ],
  );
  if (MediaQuery.sizeOf(context).width >= pageHeaderCompactWidth) {
    return showPsDialog<T>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: DialogTitle(title),
        contentPadding: const EdgeInsets.fromLTRB(Tk.s3, Tk.s3, Tk.s3, Tk.s4),
        content: SizedBox(width: 480, child: rows(ctx)),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    sheetAnimationStyle: psSheetStyle(context),
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Tk.s2, 0, Tk.s2, Tk.s3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s3, 0, Tk.s3, Tk.s2),
              child: Text(
                title,
                style: Theme.of(ctx).dialogTheme.titleTextStyle,
              ),
            ),
            rows(ctx),
          ],
        ),
      ),
    ),
  );
}

class _ChooserRow<T> extends StatelessWidget {
  const _ChooserRow({required this.option, required this.onTap});

  final ChooserOption<T> option;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Tk.radius),
      child: Padding(
        padding: const EdgeInsets.all(Tk.s3),
        child: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: c.surfaceHigh,
                borderRadius: BorderRadius.circular(Tk.radius),
              ),
              child: Icon(option.icon, size: 20, color: c.textSecondary),
            ),
            const SizedBox(width: Tk.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    option.title,
                    style: TypeRoles.name.style(c.textPrimary),
                  ),
                  if (option.body case final body?)
                    Text(body, style: TypeRoles.meta.style(c.textSecondary)),
                ],
              ),
            ),
            const SizedBox(width: Tk.s2),
            Icon(PsIcons.caretRight, size: 16, color: c.textFaint),
          ],
        ),
      ),
    );
  }
}
