import 'package:flutter/material.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/dialog_motion.dart';
import '../../core/widgets/page_parts.dart';
import '../../l10n/l10n.dart';

/// "Private", in the session bar beside the computer's name for as long as
/// Privacy Mode is on; a tap turns it off. The browser viewer's bar shows
/// the same, and both look as the Safe Mode chip does.
class PrivacyChip extends StatelessWidget {
  const PrivacyChip({required this.host, this.onTap, super.key});

  final String host;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    // A phone's bar has room for the icon only (the tip says the rest).
    final narrow = MediaQuery.sizeOf(context).width < 520;
    return Tooltip(
      message: l.privacyChipTip(host),
      child: Material(
        color: c.accentMuted,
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
                  PsIcons.detective,
                  size: 14,
                  color: c.accent,
                  semanticLabel: narrow ? l.privacyChip : null,
                ),
                if (!narrow) ...<Widget>[
                  const SizedBox(width: 6),
                  Text(
                    l.privacyChip,
                    style: TextStyle(
                      fontSize: 12,
                      height: 16 / 12,
                      fontWeight: FontWeight.w600,
                      color: c.accent,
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

/// The first time on this device: what the person at [host] will see
/// ("[name] is working on this computer"), that it holds their keyboard,
/// mouse and sound, and that it ends locked. True for Turn On.
Future<bool> confirmPrivacy(
  BuildContext context, {
  required String host,
  required String name,
}) async {
  final l = context.l10n;
  final go = await showPsDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: DialogTitle(l.privacyConfirmTitle),
      content: DialogWidth(child: Text(l.privacyConfirmBody(host, name))),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l.privacyConfirmOk),
        ),
      ],
    ),
  );
  return go == true;
}
