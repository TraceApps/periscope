import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/widgets/adaptive.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';
import 'page_parts.dart';
import 'dialog_motion.dart';

/// Whether [prompt] asks for a one-time code (an authenticator app, Duo, a
/// text message) rather than a password: those get a number pad and the
/// platform's code autofill.
bool isCodePrompt(String prompt) => RegExp(
  r'code|otp|token|verification|one-time|2fa|passcode|pin\b',
  caseSensitive: false,
).hasMatch(prompt);

/// Answers what an SSH server asks during sign-in (keyboard-interactive):
/// one field per prompt, hidden unless the server says to show it. Null
/// when canceled.
Future<List<String>?> promptSignIn(
  BuildContext context, {
  required String host,
  required SSHUserInfoRequest request,
}) => showPsDialog<List<String>>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _SignInDialog(host: host, request: request),
);

class _SignInDialog extends StatefulWidget {
  const _SignInDialog({required this.host, required this.request});

  final String host;
  final SSHUserInfoRequest request;

  @override
  State<_SignInDialog> createState() => _SignInDialogState();
}

class _SignInDialogState extends State<_SignInDialog> {
  /// The prompts whose answer is shown as typed, by the person's choice.
  final Set<int> _shown = <int>{};
  // Owned here so they outlive the closing animation, which still draws
  // the fields.
  late final List<TextEditingController> _fields = <TextEditingController>[
    for (final _ in widget.request.prompts) TextEditingController(),
  ];

  @override
  void dispose() {
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  void _submit() =>
      Navigator.of(context).pop(<String>[for (final f in _fields) f.text]);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final r = widget.request;
    final name = r.name.trim();
    final instruction = r.instruction.trim();
    return AlertDialog(
      title: DialogTitle(name.isEmpty ? l.sshSignInTo(widget.host) : name),
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (instruction.isNotEmpty) ...<Widget>[
              Text(instruction),
              const SizedBox(height: 12),
            ],
            for (final (i, p) in r.prompts.indexed) ...<Widget>[
              if (i > 0) const SizedBox(height: 12),
              LabeledField(
                label: p.promptText.trim().replaceFirst(RegExp(r':\s*$'), ''),
                child: TextField(
                  controller: _fields[i],
                  autofocus: i == 0,
                  obscureText:
                      !p.echo &&
                      !isCodePrompt(p.promptText) &&
                      !_shown.contains(i),
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: isCodePrompt(p.promptText)
                      ? TextInputType.number
                      : TextInputType.visiblePassword,
                  autofillHints: isCodePrompt(p.promptText)
                      ? const <String>[AutofillHints.oneTimeCode]
                      : null,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.deny(RegExp(r'[\r\n]')),
                  ],
                  textInputAction: i == r.prompts.length - 1
                      ? TextInputAction.done
                      : TextInputAction.next,
                  onSubmitted: (_) {
                    if (i == r.prompts.length - 1) _submit();
                  },
                  decoration: InputDecoration(
                    // An answer that is hidden can be shown, as every password.
                    suffixIcon: !p.echo && !isCodePrompt(p.promptText)
                        ? IconButton(
                            tooltip: _shown.contains(i)
                                ? l.passwordHide
                                : l.passwordShow,
                            icon: Icon(
                              _shown.contains(i)
                                  ? PsIcons.eyeSlash
                                  : PsIcons.eye,
                              size: 18,
                            ),
                            onPressed: () => setState(() {
                              if (!_shown.remove(i)) _shown.add(i);
                            }),
                          )
                        : null,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(onPressed: _submit, child: Text(l.sshSignIn)),
      ],
    );
  }
}
