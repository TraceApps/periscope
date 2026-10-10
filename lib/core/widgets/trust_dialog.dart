import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../../l10n/l10n.dart';

/// A fingerprint as it's compared by eye against the host: a hex digest
/// (a certificate's) as colon-separated pairs, two lines for SHA-256, the way
/// `openssl x509 -fingerprint` and most server tools print it; an SSH key's
/// `SHA256:<base64>` in groups of four. The web console's fingerprint() is
/// the same.
String formatFingerprint(String hex) {
  if (hex.startsWith('SHA256:')) {
    final rest = hex.substring(7);
    return 'SHA256: ${<String>[for (var i = 0; i < rest.length; i += 4) rest.substring(i, (i + 4).clamp(0, rest.length))].join(' ')}';
  }
  if (!RegExp(r'^[0-9a-fA-F:]+$').hasMatch(hex)) return hex;
  final clean = hex.replaceAll(RegExp('[^0-9a-fA-F]'), '').toUpperCase();
  final pairs = <String>[
    for (var i = 0; i + 1 < clean.length; i += 2) clean.substring(i, i + 2),
  ];
  if (pairs.length <= 16) return pairs.join(':');
  return '${pairs.sublist(0, 16).join(':')}\n${pairs.sublist(16).join(':')}';
}

/// Asks whether to trust a server identity: an SSH host key or an RDP
/// certificate. Resolves true only on an explicit accept.
///
/// [danger] is for a changed identity, where accepting is the risky choice,
/// so the safe choice becomes the prominent button.
Future<bool> showTrustDialog(
  BuildContext context, {
  required String title,
  required String body,
  required List<(String, String)> details,
  required String acceptLabel,
  bool danger = false,
}) async {
  final c = PsColors.of(context);
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final t = Theme.of(ctx).textTheme;
      return AlertDialog(
        title: Row(
          children: <Widget>[
            Icon(
              danger ? PsIcons.shieldWarning : PsIcons.shieldCheck,
              color: danger ? c.danger : c.accent,
              size: 22,
            ),
            const SizedBox(width: Tk.s2),
            Expanded(child: Text(title)),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  body,
                  style: t.bodyMedium?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: Tk.s4),
                for (final (label, value) in details) ...<Widget>[
                  Text(
                    label,
                    style: t.labelMedium?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: Tk.s1),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: Tk.s3,
                      vertical: Tk.s2,
                    ),
                    decoration: BoxDecoration(
                      color: c.mono,
                      borderRadius: BorderRadius.circular(Tk.radius),
                      border: Border.all(color: c.border),
                    ),
                    child: SelectableText(
                      value,
                      style: monoStyle(ctx, size: 12.5),
                    ),
                  ),
                  const SizedBox(height: Tk.s3),
                ],
              ],
            ),
          ),
        ),
        actions: danger
            ? <Widget>[
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: c.danger),
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: Text(acceptLabel),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: Text(context.l10n.commonDisconnect),
                ),
              ]
            : <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: Text(context.l10n.commonCancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: Text(acceptLabel),
                ),
              ],
      );
    },
  );
  return result ?? false;
}
