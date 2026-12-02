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

/// Typed text one character at a time, for sending each as a key or as
/// text: by code point, never by UTF-16 unit, which would cut an emoji into
/// two halves that mean nothing on their own (the web goes by code point
/// too).
Iterable<String> typedCharacters(String text) =>
    text.runes.map(String.fromCharCode);

/// An invisible text field that turns the platform's soft keyboard into
/// remote keystrokes.
///
/// Each edit is diffed against the text the field held before it. The
/// field is put back to [sentinel] only when backspaces have nearly emptied
/// it (so a backspace always has something to delete) or it has grown very
/// long, both rare mid-word.
///
/// Resetting is what loses keys: the keyboard app learns of a reset only on
/// its next round trip, and an edit that lands in between is dropped by the
/// text field. It used to reset after every edit, then after a half-second
/// pause, and both lost letters (a slow "hello" arrived as "helo").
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

  static const String sentinel = '                ';

  /// Long enough that no ordinary burst of typing reaches it.
  static const int resetBeyond = 2000;

  @override
  State<SoftKeyboardCapture> createState() => _SoftKeyboardCaptureState();
}

class _SoftKeyboardCaptureState extends State<SoftKeyboardCapture> {
  final TextEditingController _controller = TextEditingController();

  /// The field's text as of the last edit already sent.
  String _last = SoftKeyboardCapture.sentinel;

  /// The text replaced by the most recent reset, until the next edit. An
  /// edit that still builds on it was made before the keyboard saw the reset.
  String? _beforeReset;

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
    if (_last != SoftKeyboardCapture.sentinel) _beforeReset = _last;
    _last = SoftKeyboardCapture.sentinel;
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
    final before = _beforeReset;
    final stale = before != null && value.startsWith(before);
    final base = stale ? before : _last;
    _beforeReset = null;
    final edit = SoftKeyboardEdit.diff(base, value);
    for (var i = 0; i < edit.backspaces; i++) {
      widget.onBackspace();
    }
    final parts = edit.inserted.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) widget.onEnter();
      if (parts[i].isNotEmpty) widget.onText(parts[i]);
    }
    _last = value;
    // A stale edit means the keyboard has yet to apply the reset; reset
    // again so both sides settle on the sentinel, whichever it applies last.
    if (stale ||
        value.length < 2 ||
        value.length > SoftKeyboardCapture.resetBeyond) {
      // Nearly out of text to delete: refill now, or the next backspace
      // would have nothing to act on and never reach the remote.
      _reset();
    }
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
            onSubmitted: (_) => widget.onEnter(),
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
              LengthLimitingTextInputFormatter(
                SoftKeyboardCapture.resetBeyond * 2,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
