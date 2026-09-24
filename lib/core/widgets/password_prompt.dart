import 'package:flutter/material.dart';

import 'password_field.dart';
import '../../l10n/l10n.dart';

/// Asks for a password or passphrase. Resolves null when canceled.
Future<String?> promptPassword(
  BuildContext context, {
  required String title,
  String? message,
  String? fieldLabel,
  String? confirmLabel,
}) async {
  final controller = TextEditingController();
  try {
    return await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (message != null) ...<Widget>[
              Text(message, style: Theme.of(ctx).textTheme.bodyMedium),
              const SizedBox(height: 12),
            ],
            PasswordField(
              controller: controller,
              labelText: fieldLabel ?? context.l10n.editorPassword,
              autofocus: true,
              onSubmitted: (v) => Navigator.of(ctx).pop(v),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: Text(confirmLabel ?? context.l10n.commonConnect),
          ),
        ],
      ),
    );
  } finally {
    controller.dispose();
  }
}
