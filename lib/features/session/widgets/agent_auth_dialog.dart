import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/spinner.dart';
import '../together_logic.dart';
import '../together_words.dart';

/// Where Periscope's agent has got to in letting this device in, as the
/// session hears it: "ask" with the ways it offers, "wait" while someone at
/// the computer decides, "wrong" after a wrong password or code, "busy" when
/// someone else is watching (methods: who, then "same" when it's this
/// device's other session). [code] is
/// the pairing code this device shows, which the computer's must match.
typedef AgentAuthState = ({String state, List<String> methods, String code});

/// Asking to be let in to a computer running Periscope's agent: pair this
/// device (someone at the computer allows it once, and it connects on its
/// own after), be let in just this once, the computer's password, or a
/// one-time code read off it. The computer decides which are offered.
///
/// It follows [auth] as the agent answers, and ends (true) when the person
/// cancels; the session closes it when the agent lets the device in.
class AgentAuthDialog extends StatefulWidget {
  const AgentAuthDialog({
    required this.host,
    required this.auth,
    required this.onPair,
    required this.onPairCode,
    required this.onOnce,
    required this.onPassword,
    required this.onCode,
    required this.onTake,
    required this.onJoin,
    required this.onBusyCancel,
    super.key,
  });

  final String host;
  final ValueNotifier<AgentAuthState?> auth;
  final VoidCallback onPair;
  final void Function(String code) onPairCode;
  final VoidCallback onOnce;
  final void Function(String password, bool remember) onPassword;
  final void Function(String code) onCode;

  /// Take Over (or Connect Anyway, with an agent from before Together):
  /// take over from whoever is on.
  final VoidCallback onTake;

  /// Join: come in watching beside whoever is on (Together).
  final VoidCallback onJoin;

  /// Cancel while someone else is watching: not connected, and the session
  /// ends with Connect Here (as the browser viewer's does), not closed.
  final VoidCallback onBusyCancel;

  @override
  State<AgentAuthDialog> createState() => _AgentAuthDialogState();
}

enum _Entry { none, password, code, pair }

class _AgentAuthDialogState extends State<AgentAuthDialog> {
  _Entry _entry = _Entry.none;
  final TextEditingController _text = TextEditingController();
  bool _remember = true;
  bool _sent = false;
  bool _reveal = false;

  @override
  void initState() {
    super.initState();
    widget.auth.addListener(_onAuth);
  }

  /// Pairing: the computer shows a code now, for typing here. Someone
  /// else watching (after a password or code was sent): a new question,
  /// with its buttons ready.
  void _onAuth() {
    if (widget.auth.value?.state == 'busy' && _sent) {
      setState(() => _sent = false);
    }
    if (widget.auth.value?.state == 'enter' && _entry != _Entry.pair) {
      setState(() {
        _entry = _Entry.pair;
        _text.clear();
        _sent = false;
      });
    }
  }

  @override
  void dispose() {
    widget.auth.removeListener(_onAuth);
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _text.text.trim();
    if (value.isEmpty) return;
    setState(() => _sent = true);
    switch (_entry) {
      case _Entry.password:
        widget.onPassword(_text.text, _remember);
      case _Entry.pair:
        widget.onPairCode(value);
      case _Entry.code || _Entry.none:
        widget.onCode(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AgentAuthState?>(
      valueListenable: widget.auth,
      builder: (context, auth, _) {
        if (auth == null) return const SizedBox.shrink();
        final wrong = auth.state == 'wrong';
        // A wrong answer comes back to the field it was typed in.
        if (wrong && _sent) {
          _sent = false;
          _text.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _text.text.length,
          );
        }
        if (auth.state == 'wait') return _waiting(context, auth.code);
        if (auth.state == 'busy') return _busy(context, auth.methods);
        if (_entry != _Entry.none) return _entering(context, wrong);
        return _choices(context, auth.methods);
      },
    );
  }

  Widget _choices(BuildContext context, List<String> methods) {
    final l = context.l10n;
    Widget choice(IconData icon, String title, String body, VoidCallback on) =>
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(body),
          contentPadding: EdgeInsets.zero,
          onTap: on,
        );
    return AlertDialog(
      title: DialogTitle(l.agentAuthTitle(widget.host)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (methods.contains('pair'))
              choice(
                PsIcons.devices,
                l.agentAuthPair,
                l.agentAuthPairBody,
                widget.onPair,
              ),
            if (methods.contains('once'))
              choice(
                PsIcons.numberCircleOne,
                l.agentAuthOnce,
                l.agentAuthOnceBody,
                widget.onOnce,
              ),
            if (methods.contains('password'))
              choice(
                PsIcons.password,
                l.agentAuthPassword,
                l.agentAuthPasswordBody,
                () => setState(() => _entry = _Entry.password),
              ),
            if (methods.contains('code'))
              choice(
                PsIcons.binary,
                l.agentAuthCode,
                l.agentAuthCodeBody,
                () => setState(() => _entry = _Entry.code),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l.commonCancel),
        ),
      ],
    );
  }

  Widget _entering(BuildContext context, bool wrong) {
    final l = context.l10n;
    final password = _entry == _Entry.password;
    final pair = _entry == _Entry.pair;
    final label = password
        ? l.agentAuthPassword
        : pair
        ? l.agentAuthPairCode
        : l.agentAuthCode;
    final error = password
        ? l.agentAuthWrongPassword
        : pair
        ? l.agentAuthWrongPairCode
        : l.agentAuthWrongCode;
    return AlertDialog(
      title: DialogTitle(pair ? l.agentAuthPair : label),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          LabeledField(label: label, child: TextField(
            controller: _text,
            autofocus: true,
            obscureText: password && !_reveal,
            enabled: !_sent,
            keyboardType: password
                ? TextInputType.visiblePassword
                : TextInputType.number,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              helperText: pair ? l.agentAuthPairEnter : null,
              helperMaxLines: 3,
              errorText: wrong && !_sent ? error : null,
              suffixIcon: password
                  ? IconButton(
                      tooltip: _reveal ? l.passwordHide : l.passwordShow,
                      icon: Icon(
                        _reveal
                            ? PsIcons.eyeSlash
                            : PsIcons.eye,
                        size: 18,
                      ),
                      onPressed: () => setState(() => _reveal = !_reveal),
                    )
                  : null,
            ),
          )),
          if (password)
            CheckboxListTile(
              value: _remember,
              onChanged: _sent
                  ? null
                  : (v) => setState(() => _remember = v ?? true),
              title: Text(l.agentAuthRemember),
              subtitle: Text(l.agentAuthRememberBody),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
            ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _sent
              ? null
              : () => setState(() {
                  _entry = _Entry.none;
                  _text.clear();
                }),
          child: Text(l.commonBack),
        ),
        FilledButton(
          onPressed: _sent ? null : _submit,
          child: Text(l.agentAuthConnect),
        ),
      ],
    );
  }

  /// Someone else is on: join them (Together), take over (its owner or an
  /// admin, or an agent from before Together, whose taking over ends their
  /// session), or wait for room; the person says (the browser viewer and
  /// the web console ask the same).
  Widget _busy(BuildContext context, List<String> said) {
    final l = context.l10n;
    final who = said.isEmpty ? '' : said.first;
    final q = togetherInUse(togetherBusyFlags(said));
    final buttons = q.buttons;
    final body = switch (q.body) {
      'join' => l.sessionInUseJoin(who, widget.host),
      'full' => l.sessionInUseFull(widget.host),
      'wait' => l.sessionInUseWait(who, widget.host),
      'tab' => l.sessionOpenHereBody(widget.host),
      'one' => l.sessionInUseOne(who, widget.host),
      _ => l.sessionInUseBody(who, widget.host),
    };
    final theme = Theme.of(context);
    return AlertDialog(
      title: DialogTitle(q.body == 'tab'
            ? l.sessionOpenHereTitle(widget.host)
            : l.sessionInUseTitle(widget.host)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(body),
          // Its owner or an admin: Take Over, and what it does.
          if (buttons.contains('take')) ...<Widget>[
            const SizedBox(height: Tk.s3),
            Text(
              l.sessionInUseTakeOverNote,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: PsColors.of(context).textSecondary,
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('in-use-cancel'),
          onPressed: () {
            widget.onBusyCancel();
            Navigator.of(context).pop(false);
          },
          child: Text(l.commonCancel),
        ),
        if (buttons.contains('take'))
          OutlinedButton(
            key: const ValueKey<String>('in-use-take'),
            onPressed: _sent ? null : _take,
            child: Text(l.sessionTakeOver),
          ),
        if (buttons.contains('join'))
          FilledButton(
            key: const ValueKey<String>('in-use-join'),
            onPressed: _sent
                ? null
                : () {
                    setState(() => _sent = true);
                    widget.onJoin();
                  },
            child: Text(l.sessionJoin),
          ),
        if (buttons.contains('anyway'))
          FilledButton(
            key: const ValueKey<String>('in-use-anyway'),
            onPressed: _sent ? null : _take,
            // This device's other session: connect here instead; someone
            // else's: connect anyway.
            child: Text(
              q.body == 'tab' ? l.sessionConnectHere : l.sessionConnectAnyway,
            ),
          ),
      ],
    );
  }

  void _take() {
    setState(() => _sent = true);
    widget.onTake();
  }

  Widget _waiting(BuildContext context, String code) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return AlertDialog(
      title: DialogTitle(l.agentAuthTitle(widget.host)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              const SizedBox.square(
                dimension: 20,
                child: PsSpinner(strokeWidth: 2.5),
              ),
              const SizedBox(width: Tk.s3),
              Expanded(child: Text(l.agentAuthWaiting)),
            ],
          ),
          const SizedBox(height: Tk.s4),
          Text(l.agentAuthCheckCode, style: theme.textTheme.bodyMedium),
          const SizedBox(height: Tk.s2),
          Text(
            code,
            style: theme.textTheme.displaySmall?.copyWith(
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              letterSpacing: 2,
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l.commonCancel),
        ),
      ],
    );
  }
}
