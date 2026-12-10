import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/widgets/adaptive.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/periscope_mark.dart';
import '../../l10n/l10n.dart';
import 'app_lock.dart';
import 'pin_pad.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/dialog_motion.dart';

/// Covers the whole app, sessions and dialogs included, while [lock] is
/// locked.
///
/// What is underneath keeps running but cannot take focus, so a hardware
/// keyboard typing the PIN never reaches a remote desktop behind it.
class LockGate extends StatelessWidget {
  const LockGate({
    required this.lock,
    required this.onErase,
    required this.child,
    super.key,
  });

  final AppLock lock;

  /// Removes everything Periscope stores; for a forgotten PIN.
  final Future<void> Function() onErase;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: lock,
      builder: (context, _) {
        final locked = lock.locked;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ExcludeFocus(
              excluding: locked,
              child: ExcludeSemantics(excluding: locked, child: child),
            ),
            // Its own navigator: this sits above the app's, and the lock
            // screen needs one for its dialog and an overlay for tooltips.
            if (locked)
              HeroControllerScope.none(
                child: Navigator(
                  onGenerateRoute: (_) => PageRouteBuilder<void>(
                    pageBuilder: (_, _, _) =>
                        LockScreen(lock: lock, onErase: onErase),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({required this.lock, required this.onErase, super.key});

  final AppLock lock;
  final Future<void> Function() onErase;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  int _errors = 0;
  bool _wrong = false;
  // The keychain couldn't be read: not a wrong PIN, and said as such.
  bool _unavailable = false;
  bool _busy = false;
  int _prompted = -1;
  Timer? _tick;

  /// Whether the PIN pad shows. With biometrics on it waits behind the
  /// system prompt, and appears only if that is canceled or fails, or the
  /// user asks for it.
  late bool _showPin = !widget.lock.useBiometrics;

  AppLock get _lock => widget.lock;

  @override
  void initState() {
    super.initState();
    _lock.addListener(_maybePrompt);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybePrompt());
    _startTicking();
  }

  @override
  void dispose() {
    _lock.removeListener(_maybePrompt);
    _tick?.cancel();
    super.dispose();
  }

  /// Asks for a fingerprint once each time the lock asks for it: when the
  /// screen appears, and when the app returns to it.
  void _maybePrompt() {
    if (!mounted || !_lock.useBiometrics) return;
    if (_prompted == _lock.biometricPrompt) return;
    _prompted = _lock.biometricPrompt;
    // Each return to the app starts again at the fingerprint.
    if (_showPin) setState(() => _showPin = false);
    _biometric();
  }

  Future<void> _biometric() async {
    final ok = await _lock.unlockWithBiometrics(
      context.l10n.lockBiometricReason,
    );
    if (!ok && mounted && !_showPin) setState(() => _showPin = true);
  }

  /// Counts down a wait for wrong PINs, and stops once it is over.
  void _startTicking() {
    _tick?.cancel();
    if (_lock.wait == Duration.zero) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() {});
      if (_lock.wait == Duration.zero) t.cancel();
    });
  }

  Future<void> _submit(String pin) async {
    setState(() => _busy = true);
    final result = await _lock.unlockWithPin(pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _unavailable = result == PinResult.unavailable;
      if (result != PinResult.ok) {
        _wrong = !_unavailable;
        _errors++;
      }
    });
    _startTicking();
  }

  String _message(AppLocalizations l) {
    final wait = _lock.wait;
    if (wait > Duration.zero) {
      final s = wait.inSeconds + 1;
      final time = s >= 60
          ? '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}'
          : '0:${s.toString().padLeft(2, '0')}';
      return l.lockWait(time);
    }
    if (_unavailable) return l.lockKeychainUnavailable;
    if (_wrong) return l.lockWrong(_lock.triesLeft);
    if (!_showPin) return l.lockBiometricHint;
    return l.lockEnterPin;
  }

  Future<void> _forgot() async {
    final l = context.l10n;
    final erase = await showPsDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(PsIcons.broom),
        title: DialogTitle(l.lockForgotTitle),
        content: Text(l.lockForgotBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l.commonCancel),
          ),
          FilledButton(
            style: dangerButtonStyle(ctx),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l.lockEraseEverything),
          ),
        ],
      ),
    );
    if (erase == true) await _lock.eraseAndUnlock(widget.onErase);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final waiting = _lock.wait > Duration.zero;
    final message = _message(l);

    final heading = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const PeriscopeMark(size: 64),
        const SizedBox(height: Tk.s4),
        Text(l.lockTitle, style: t.headlineSmall, textAlign: TextAlign.center),
        const SizedBox(height: Tk.s2),
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : Tk.quick,
          switchInCurve: Tk.ease,
          switchOutCurve: Tk.exitReverse,
          child: Text(
            message,
            key: ValueKey<String>(message),
            textAlign: TextAlign.center,
            style: t.bodyMedium?.copyWith(
              color: _wrong || _unavailable || waiting
                  ? c.danger
                  : c.textSecondary,
            ),
          ),
        ),
      ],
    );
    final pad = FittedBox(
      fit: BoxFit.scaleDown,
      child: PinPad(
        length: _lock.settings.lockPinLength,
        errorGeneration: _errors,
        enabled: !waiting,
        busy: _busy,
        onSubmit: _submit,
        onBiometric: _lock.useBiometrics ? _biometric : null,
      ),
    );
    final Widget unlock = _showPin
        ? pad
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              IconButton.filledTonal(
                tooltip: l.lockUseBiometrics,
                iconSize: 44,
                padding: const EdgeInsets.all(Tk.s5),
                onPressed: _biometric,
                icon: const Icon(PsIcons.fingerprint),
              ),
              const SizedBox(height: Tk.s4),
              TextButton(
                onPressed: () => setState(() => _showPin = true),
                child: Text(l.lockUsePin),
              ),
            ],
          );
    final Widget forgot = _showPin
        ? TextButton(onPressed: _forgot, child: Text(l.lockForgot))
        : const SizedBox.shrink();

    return Material(
      color: c.canvas,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            // A phone on its side has no room for the pad under the heading,
            // and a foldable's crease would cut through it: heading on one
            // side, pad on the other.
            final hinge = verticalHingeX(context);
            final left =
                hinge != null && hinge > 200 && box.maxWidth - hinge > 200
                ? hinge
                : null;
            if (left != null ||
                (box.maxHeight < 560 && box.maxWidth > box.maxHeight)) {
              final headingSide = Padding(
                padding: const EdgeInsets.all(Tk.s4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    heading,
                    const SizedBox(height: Tk.s3),
                    forgot,
                  ],
                ),
              );
              return Row(
                children: <Widget>[
                  if (left != null)
                    SizedBox(width: left, child: headingSide)
                  else
                    Expanded(child: headingSide),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(Tk.s3),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 380),
                          child: unlock,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.all(Tk.s5),
                  child: Column(
                    children: <Widget>[
                      const Spacer(),
                      heading,
                      const SizedBox(height: Tk.s6),
                      Flexible(flex: 6, child: unlock),
                      const SizedBox(height: Tk.s3),
                      forgot,
                      const Spacer(),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Chooses a new PIN: typed once, then again to confirm. Pops with the PIN,
/// or null when abandoned.
class ChoosePinScreen extends StatefulWidget {
  const ChoosePinScreen({super.key});

  @override
  State<ChoosePinScreen> createState() => _ChoosePinScreenState();
}

class _ChoosePinScreenState extends State<ChoosePinScreen> {
  String? _first;
  bool _mismatch = false;
  int _errors = 0;

  void _submit(String pin) {
    final first = _first;
    if (first == null) {
      setState(() {
        _first = pin;
        _mismatch = false;
      });
    } else if (pin == first) {
      Navigator.of(context).pop(pin);
    } else {
      setState(() {
        _first = null;
        _mismatch = true;
        _errors++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final confirming = _first != null;
    return Scaffold(
      appBar: AppBar(title: Text(l.settingsAppLockTitle)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Tk.s5),
            child: Column(
              children: <Widget>[
                Text(
                  confirming ? l.pinConfirmTitle : l.pinChooseTitle,
                  style: t.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Tk.s2),
                Text(
                  _mismatch
                      ? l.pinMismatch
                      : confirming
                      ? l.pinConfirmBody
                      : l.pinChooseBody,
                  textAlign: TextAlign.center,
                  style: t.bodyMedium?.copyWith(
                    color: _mismatch ? c.danger : c.textSecondary,
                  ),
                ),
                const SizedBox(height: Tk.s6),
                PinPad(
                  // A fresh pad for the second entry, so it starts empty.
                  key: ValueKey<bool>(confirming),
                  length: _first?.length,
                  errorGeneration: _errors,
                  onSubmit: _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for the current PIN (or a fingerprint) before the lock is changed or
/// turned off. Pops with true once it is given.
class ConfirmPinScreen extends StatefulWidget {
  const ConfirmPinScreen({required this.lock, super.key});

  final AppLock lock;

  @override
  State<ConfirmPinScreen> createState() => _ConfirmPinScreenState();
}

class _ConfirmPinScreenState extends State<ConfirmPinScreen> {
  int _errors = 0;
  bool _busy = false;
  String? _error;
  Timer? _waitOver;

  @override
  void dispose() {
    _waitOver?.cancel();
    super.dispose();
  }

  Future<void> _submit(String pin) async {
    setState(() => _busy = true);
    final result = await widget.lock.checkPin(pin);
    if (!mounted) return;
    if (result == PinResult.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    final l = context.l10n;
    setState(() {
      _busy = false;
      _errors++;
      _error = result == PinResult.unavailable
          ? l.lockKeychainUnavailable
          : widget.lock.wait > Duration.zero
          ? l.lockWaitShort
          : l.lockWrong(widget.lock.triesLeft);
    });
    final wait = widget.lock.wait;
    if (wait > Duration.zero) {
      _waitOver?.cancel();
      _waitOver = Timer(wait, () {
        if (mounted) setState(() => _error = null);
      });
    }
  }

  Future<void> _biometric() async {
    final ok = await widget.lock.hold(
      () =>
          widget.lock.biometrics.authenticate(context.l10n.lockBiometricReason),
    );
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(l.settingsAppLockTitle)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Tk.s5),
            child: Column(
              children: <Widget>[
                Text(l.pinVerifyTitle, style: t.headlineSmall),
                const SizedBox(height: Tk.s2),
                Text(
                  _error ?? l.pinVerifyBody,
                  textAlign: TextAlign.center,
                  style: t.bodyMedium?.copyWith(
                    color: _error != null ? c.danger : c.textSecondary,
                  ),
                ),
                const SizedBox(height: Tk.s6),
                PinPad(
                  length: widget.lock.settings.lockPinLength,
                  errorGeneration: _errors,
                  enabled: widget.lock.wait == Duration.zero,
                  busy: _busy,
                  onSubmit: _submit,
                  onBiometric: widget.lock.useBiometrics ? _biometric : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
