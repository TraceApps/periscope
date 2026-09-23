import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// What a soft keyboard edit amounts to, as remote keystrokes.
class SoftKeyboardEdit {
  const SoftKeyboardEdit(this.backspaces, this.inserted);

  final int backspaces;
  final String inserted;

  /// Diffs an edit against the text the field held before it.
  ///
  /// Soft keyboards talk to text fields, not key handlers: they replace text
  /// rather than pressing keys, and a backspace on an empty field is often
  /// never sent at all. Keeping [before] non-empty and diffing each change
  /// recovers both typing and deletion from any keyboard.
  static SoftKeyboardEdit diff(String before, String after) {
    var prefix = 0;
    final max = before.length < after.length ? before.length : after.length;
    while (prefix < max &&
        before.codeUnitAt(prefix) == after.codeUnitAt(prefix)) {
      prefix++;
    }
    return SoftKeyboardEdit(before.length - prefix, after.substring(prefix));
  }
}

/// An invisible text field that turns the platform's soft keyboard into
/// remote keystrokes.
///
/// The field is reset to [sentinel] after every edit, so it never
/// accumulates text and a backspace always has something to delete.
class SoftKeyboardCapture extends StatefulWidget {
  const SoftKeyboardCapture({
    required this.focusNode,
    required this.onText,
    required this.onBackspace,
    required this.onEnter,
    super.key,
  });

  final FocusNode focusNode;
  final ValueChanged<String> onText;
  final VoidCallback onBackspace;
  final VoidCallback onEnter;

  static const String sentinel = '    ';

  @override
  State<SoftKeyboardCapture> createState() => _SoftKeyboardCaptureState();
}

class _SoftKeyboardCaptureState extends State<SoftKeyboardCapture> {
  final TextEditingController _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _reset() {
    _controller.value = const TextEditingValue(
      text: SoftKeyboardCapture.sentinel,
      selection: TextSelection.collapsed(
        offset: SoftKeyboardCapture.sentinel.length,
      ),
    );
  }

  void _onChanged(String value) {
    // Mid-composition (a word being built on a predictive keyboard) the text
    // is provisional; wait until the keyboard commits it.
    if (!_controller.value.composing.isCollapsed) return;
    final edit = SoftKeyboardEdit.diff(SoftKeyboardCapture.sentinel, value);
    for (var i = 0; i < edit.backspaces; i++) {
      widget.onBackspace();
    }
    final parts = edit.inserted.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) widget.onEnter();
      if (parts[i].isNotEmpty) widget.onText(parts[i]);
    }
    _reset();
  }

  @override
  Widget build(BuildContext context) {
    // Present in the tree so the keyboard has a client, but not visible or
    // hit-testable: taps belong to the remote desktop underneath.
    return IgnorePointer(
      child: Opacity(
        opacity: 0,
        child: SizedBox(
          width: 1,
          height: 1,
          child: TextField(
            focusNode: widget.focusNode,
            controller: _controller,
            onChanged: _onChanged,
            onSubmitted: (_) {
              widget.onEnter();
              _reset();
            },
            // Keeps the keyboard open after Enter; the default unfocuses.
            onEditingComplete: () {},
            // Prediction and autocorrect rewrite what was typed after the
            // fact, which cannot be taken back once sent to a remote machine.
            keyboardType: TextInputType.visiblePassword,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            smartDashesType: SmartDashesType.disabled,
            smartQuotesType: SmartQuotesType.disabled,
            textCapitalization: TextCapitalization.none,
            textInputAction: TextInputAction.send,
            showCursor: false,
            enableInteractiveSelection: false,
            decoration: const InputDecoration.collapsed(hintText: null),
            style: const TextStyle(color: Colors.transparent, fontSize: 1),
            inputFormatters: <TextInputFormatter>[
              // Never let the field grow; every edit is consumed immediately.
              LengthLimitingTextInputFormatter(64),
            ],
          ),
        ),
      ),
    );
  }
}
