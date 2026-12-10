import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';

/// Dots for the digits typed so far, and a number pad.
///
/// With [length] set, the PIN is submitted as soon as that many digits are
/// in; without it, a Continue button submits anything from [minLength] to
/// [maxLength] digits. A hardware keyboard works too: digits, Backspace and
/// Enter. Bumping [errorGeneration] shakes the dots and clears them.
class PinPad extends StatefulWidget {
  const PinPad({
    required this.onSubmit,
    this.length,
    this.minLength = 4,
    this.maxLength = 8,
    this.errorGeneration = 0,
    this.enabled = true,
    this.onBiometric,
    this.busy = false,
    super.key,
  });

  final ValueChanged<String> onSubmit;
  final int? length;
  final int minLength;
  final int maxLength;
  final int errorGeneration;
  final bool enabled;

  /// Shows a fingerprint key in the pad's bottom-left corner.
  final VoidCallback? onBiometric;

  /// A PIN is being checked; the pad waits.
  final bool busy;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> with SingleTickerProviderStateMixin {
  String _pin = '';
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  final FocusNode _focus = FocusNode(debugLabel: 'pin pad');

  int get _max => widget.length ?? widget.maxLength;
  bool get _live => widget.enabled && !widget.busy;

  @override
  void didUpdateWidget(PinPad old) {
    super.didUpdateWidget(old);
    if (widget.errorGeneration != old.errorGeneration) {
      _pin = '';
      // With less motion, no shake: the dots empty and the words say why.
      if (!MediaQuery.disableAnimationsOf(context)) _shake.forward(from: 0);
      HapticFeedback.heavyImpact();
    }
  }

  @override
  void dispose() {
    _shake.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _digit(String d) {
    if (!_live || _pin.length >= _max) return;
    HapticFeedback.selectionClick();
    setState(() => _pin += d);
    if (widget.length != null && _pin.length == widget.length) _submit();
  }

  void _backspace() {
    if (!_live || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  void _clear() {
    if (!_live) return;
    setState(() => _pin = '');
  }

  void _submit() {
    if (!_live || _pin.length < widget.minLength) return;
    final pin = _pin;
    // A PIN being chosen keeps its digits for the next step to clear; one
    // being checked is cleared by an error or by the screen going away.
    widget.onSubmit(pin);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final ch = event.character;
    if (ch != null && ch.length == 1 && '0123456789'.contains(ch)) {
      _digit(ch);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      _backspace();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _submit();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final dots = widget.length ?? math.max(widget.minLength, _pin.length);
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AnimatedBuilder(
            animation: _shake,
            builder: (context, child) {
              final t = _shake.value;
              final dx = math.sin(t * math.pi * 6) * 12 * (1 - t);
              return Transform.translate(offset: Offset(dx, 0), child: child);
            },
            child: Semantics(
              label: l.pinDigitsEntered(_pin.length),
              child: SizedBox(
                height: 20,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (var i = 0; i < dots; i++)
                      AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : Tk.quick,
                        curve: Tk.ease,
                        margin: const EdgeInsets.symmetric(horizontal: 7),
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _pin.length
                              ? c.accent
                              : Colors.transparent,
                          border: Border.all(
                            color: i < _pin.length ? c.accent : c.borderStrong,
                            width: 2,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: Tk.s5),
          for (final row in const <List<String>>[
            <String>['1', '2', '3'],
            <String>['4', '5', '6'],
            <String>['7', '8', '9'],
          ])
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final d in row)
                  _Key(onTap: _live ? () => _digit(d) : null, label: d),
              ],
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (widget.onBiometric != null)
                _Key(
                  onTap: widget.enabled ? widget.onBiometric : null,
                  icon: PsIcons.fingerprint,
                  tooltip: l.lockUseBiometrics,
                )
              else
                const _Key(),
              _Key(onTap: _live ? () => _digit('0') : null, label: '0'),
              _Key(
                onTap: _live && _pin.isNotEmpty ? _backspace : null,
                onLongPress: _live ? _clear : null,
                icon: PsIcons.backspace,
                tooltip: l.pinBackspace,
              ),
            ],
          ),
          if (widget.length == null) ...<Widget>[
            const SizedBox(height: Tk.s4),
            SizedBox(
              width: 3 * 84,
              child: FilledButton(
                onPressed: _live && _pin.length >= widget.minLength
                    ? _submit
                    : null,
                child: Text(l.pinContinue),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    this.onTap,
    this.onLongPress,
    this.label,
    this.icon,
    this.tooltip,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? label;
  final IconData? icon;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    const size = 72.0;
    if (label == null && icon == null) {
      return const SizedBox(width: size + 12, height: size + 12);
    }
    final enabled = onTap != null;
    Widget key = Padding(
      padding: const EdgeInsets.all(6),
      child: Material(
        color: label != null ? c.surfaceRaised : Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: SizedBox.square(
            dimension: size,
            child: Center(
              child: label != null
                  ? Text(
                      label!,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w500,
                        color: enabled ? c.textPrimary : c.textFaint,
                      ),
                    )
                  : Icon(
                      icon,
                      size: 28,
                      color: enabled ? c.textSecondary : c.textFaint,
                    ),
            ),
          ),
        ),
      ),
    );
    if (tooltip != null) key = Tooltip(message: tooltip, child: key);
    return key;
  }
}
