import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../theme/tokens.dart';
import 'page_parts.dart';

/// Password input with a reveal toggle.
///
/// Typing a password blind is the main cause of "authentication failed" on a
/// credential that was correct all along, so revealing it must always be one
/// tap away. The toggle starts hidden, and the state is per field rather than
/// global so revealing one does not reveal another.
class PasswordField extends StatefulWidget {
  const PasswordField({
    required this.controller,
    this.labelText,
    this.hintText,
    this.helperText,
    this.autofocus = false,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;

  /// Defaults to "Password" in the current language.
  final String? labelText;
  final String? hintText;
  final String? helperText;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return LabeledField(label: widget.labelText ?? context.l10n.editorPassword, child: TextFormField(
      controller: widget.controller,
      obscureText: _obscured,
      autofocus: widget.autofocus,
      onFieldSubmitted: widget.onSubmitted,
      // Password managers should not try to autofill or autocorrect this.
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        hintText: widget.hintText,
        helperText: widget.helperText,
        helperMaxLines: 2,
        suffixIcon: IconButton(
          onPressed: () => setState(() => _obscured = !_obscured),
          iconSize: 18,
          splashRadius: Tk.minTap / 2,
          tooltip: _obscured
              ? context.l10n.passwordShow
              : context.l10n.passwordHide,
          color: c.textFaint,
          icon: Icon(
            _obscured
                ? PsIcons.eye
                : PsIcons.eyeSlash,
          ),
        ),
      ),
    ));
  }
}
