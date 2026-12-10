import 'package:flutter/material.dart';

import 'password_field.dart';
import '../../l10n/l10n.dart';
import 'page_parts.dart';
import 'dialog_motion.dart';

/// Asks for a password or passphrase. Resolves null when canceled.
Future<String?> promptPassword(
  BuildContext context, {
  required String title,
  String? message,
  String? fieldLabel,
  String? confirmLabel,
}) => showPsDialog<String>(
  context: context,
  builder: (_) => _PasswordDialog(
    title: title,
    message: message,
    fieldLabel: fieldLabel ?? context.l10n.editorPassword,
    confirmLabel: confirmLabel ?? context.l10n.commonConnect,
  ),
);

/// The dialog owns its field's controller, so the controller outlives the
/// dialog's closing animation, which still draws the field. Disposed when
/// the caller's future resolved, as this once was, it was used after
/// disposal on every close.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({
    required this.title,
    required this.message,
    required this.fieldLabel,
    required this.confirmLabel,
  });

  final String title;
  final String? message;
  final String fieldLabel;
  final String confirmLabel;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    return AlertDialog(
      title: DialogTitle(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (message != null) ...<Widget>[
            Text(message, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 12),
          ],
          PasswordField(
            controller: _controller,
            labelText: widget.fieldLabel,
            autofocus: true,
            onSubmitted: (v) => Navigator.of(context).pop(v),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
