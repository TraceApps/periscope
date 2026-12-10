import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import 'periscope_server.dart';

/// How strong a new password is, as it's typed, as the web console's meter
/// shows it: four bars, a word, and what would make it better. The server
/// judges it ([judge], PeriscopeServer.passwordStrength), the same way it
/// judges its Strong policy, so the meter and the server never disagree.
/// [onOk] says whether the server would take it (always, without a Strong
/// policy, or from a server too old to judge).
class StrengthMeter extends StatefulWidget {
  const StrengthMeter({
    required this.password,
    required this.judge,
    this.onOk,
    this.also = const <Listenable>[],
    super.key,
  });

  final TextEditingController password;

  /// What else the judgment depends on (the name and username fields): it's
  /// asked again when they change.
  final List<Listenable> also;
  final Future<PasswordStrength?> Function(String password) judge;
  final ValueChanged<bool>? onOk;

  @override
  State<StrengthMeter> createState() => _StrengthMeterState();
}

class _StrengthMeterState extends State<StrengthMeter> {
  PasswordStrength? _result;

  /// Asked, and no answer yet for what's typed now.
  bool _checking = false;

  /// The server can't judge (unreachable, or too old): the meter steps aside.
  bool _silent = false;
  Timer? _wait;
  bool? _lastOk;

  @override
  void initState() {
    super.initState();
    widget.password.addListener(_typed);
    for (final l in widget.also) {
      l.addListener(_typed);
    }
  }

  @override
  void didUpdateWidget(StrengthMeter old) {
    super.didUpdateWidget(old);
    old.password.removeListener(_typed);
    for (final l in old.also) {
      l.removeListener(_typed);
    }
    widget.password.addListener(_typed);
    for (final l in widget.also) {
      l.addListener(_typed);
    }
  }

  @override
  void dispose() {
    widget.password.removeListener(_typed);
    for (final l in widget.also) {
      l.removeListener(_typed);
    }
    _wait?.cancel();
    super.dispose();
  }

  void _say(bool ok) {
    if (_lastOk == ok) return;
    _lastOk = ok;
    widget.onOk?.call(ok);
  }

  void _typed() {
    _wait?.cancel();
    final pw = widget.password.text;
    if (pw.isEmpty) {
      setState(() {
        _result = null;
        _checking = false;
      });
      // Nothing typed: the form's own "a password, please" decides.
      _say(true);
      return;
    }
    setState(() => _checking = true);
    // On a server that holds out for Strong, not ready until it's answered
    // for what's typed now (Enter at once doesn't send a weak one).
    if (_result?.required ?? false) _say(false);
    // A moment after typing stops, and only the latest answer counts.
    _wait = Timer(const Duration(milliseconds: 150), () async {
      final r = await widget.judge(pw);
      if (!mounted || widget.password.text != pw) return;
      setState(() {
        _checking = false;
        _silent = r == null;
        _result = r;
      });
      _say(r?.ok ?? true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final r = _result;
    if (widget.password.text.isEmpty || _silent) {
      return const SizedBox.shrink();
    }
    final score = (r?.score ?? 0).clamp(0, 4);
    // Weak and very weak in danger, fair in brass, strong in green, as the
    // web console's.
    final colors = <Color>[
      c.danger,
      c.danger,
      c.accent,
      c.reachable,
      c.reachable,
    ];
    final words = <String>[
      l.strengthVeryWeak,
      l.strengthWeak,
      l.strengthFair,
      l.strengthStrong,
      l.strengthVeryStrong,
    ];
    final tips = <String>[
      if (r != null && r.score < 4) ...<String>[
        if (r.warning.isNotEmpty) r.warning,
        ...r.suggestions,
      ],
    ];
    return Padding(
      padding: const EdgeInsets.only(top: Tk.s2),
      child: Semantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                for (var i = 1; i <= 4; i++) ...<Widget>[
                  if (i > 1) const SizedBox(width: 4),
                  Expanded(
                    child: AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : Tk.quick,
                      curve: Tk.ease,
                      height: 5,
                      decoration: BoxDecoration(
                        color: r != null && score >= i
                            ? colors[score]
                            : c.borderStrong,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: Tk.s2,
              children: <Widget>[
                if (r == null || _checking && r.score == 0)
                  Text(
                    l.strengthChecking,
                    style: t.bodySmall?.copyWith(color: c.textFaint),
                  )
                else
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      words[score],
                      style: t.bodySmall?.copyWith(
                        color: colors[score],
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (r != null && !r.ok)
                  Text(
                    l.strengthRequired,
                    style: t.bodySmall?.copyWith(color: c.danger),
                  ),
              ],
            ),
            for (final tip in tips)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '•  $tip',
                  style: t.bodySmall?.copyWith(color: c.textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
