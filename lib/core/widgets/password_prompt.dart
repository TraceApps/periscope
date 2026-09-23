import 'package:flutter/material.dart';

import 'password_field.dart';

/// Asks for a password or passphrase. Resolves null when cancelled.
Future<String?> promptPassword(
  BuildContext context, {
  required String title,
  String? message,
  String fieldLabel = 'Password',
  String confirmLabel = 'Connect',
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
              labelText: fieldLabel,
              autofocus: true,
              onSubmitted: (v) => Navigator.of(ctx).pop(v),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  } finally {
    controller.dispose();
  }
}
