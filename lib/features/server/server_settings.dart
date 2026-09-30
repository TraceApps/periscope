import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_field.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import 'help_someone.dart';
import 'periscope_server.dart';

/// Settings > Periscope Server: signing in to one, and who's signed in.
class ServerSettings extends StatelessWidget {
  const ServerSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final server = AppScope.of(context).server;
    if (server == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: server,
      builder: (context, _) =>
          server.signedIn ? _SignedIn(server) : _SignedOut(server),
    );
  }
}

class _SignedOut extends StatelessWidget {
  const _SignedOut(this.server);
  final PeriscopeServer server;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return SettingsGroup(
      footer: l.serverFooter,
      children: <Widget>[
        SettingsRow(
          icon: Icons.dns_outlined,
          title: l.serverNotSignedIn,
          subtitle: l.serverNotSignedInBody,
        ),
        SettingsLink(
          icon: Icons.login_rounded,
          title: l.serverSignIn,
          onTap: () => unawaited(showServerSignIn(context, server)),
        ),
      ],
    );
  }
}

class _SignedIn extends StatelessWidget {
  const _SignedIn(this.server);
  final PeriscopeServer server;

  Future<void> _signOut(BuildContext context) async {
    final l = context.l10n;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.serverSignOutTitle),
        content: Text(l.serverSignOutBody(server.title)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l.serverSignOut),
          ),
        ],
      ),
    );
    if (go == true) await server.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final devices = server.devices;
    final online = devices.where((d) => d.online).length;
    final error = server.error;
    return SettingsGroup(
      footer: l.serverSignedInFooter,
      children: <Widget>[
        SettingsRow(
          icon: Icons.account_circle_outlined,
          title: server.accountName ?? server.username ?? '',
          subtitle: l.serverAccountOn(server.username ?? '', server.title),
        ),
        SettingsRow(
          icon: error != null
              ? Icons.error_outline
              : Icons.desktop_windows_outlined,
          iconColor: error != null ? Theme.of(context).colorScheme.error : null,
          title: !server.loaded
              ? l.serverLoading
              : l.serverComputers(devices.length, online),
          subtitle: error ?? l.serverComputersBody,
          trailing: IconButton(
            tooltip: l.serverRefresh,
            icon: const Icon(Icons.refresh_rounded, size: 20),
            onPressed: () => unawaited(server.refresh()),
          ),
        ),
        SettingsLink(
          icon: Icons.support_agent_rounded,
          title: l.serverHelpSomeone,
          subtitle: l.serverHelpSomeoneBody,
          onTap: () => unawaited(showHelpSomeone(context, server)),
        ),
        SettingsLink(
          icon: Icons.admin_panel_settings_outlined,
          title: l.serverOpenInBrowser,
          subtitle: l.serverOpenInBrowserBody,
          onTap: () => unawaited(
            launchUrl(
              Uri.parse(server.url!),
              mode: LaunchMode.externalApplication,
            ),
          ),
        ),
        SettingsLink(
          icon: Icons.logout_rounded,
          title: l.serverSignOut,
          onTap: () => unawaited(_signOut(context)),
        ),
      ],
    );
  }
}

/// Asks for a server's address, a username and a password, and signs in;
/// true once signed in.
Future<bool> showServerSignIn(BuildContext context, PeriscopeServer server) =>
    showDialog<bool>(
      context: context,
      builder: (_) => _SignInDialog(server),
    ).then((v) => v ?? false);

class _SignInDialog extends StatefulWidget {
  const _SignInDialog(this.server);
  final PeriscopeServer server;

  @override
  State<_SignInDialog> createState() => _SignInDialogState();
}

class _SignInDialogState extends State<_SignInDialog> {
  late final TextEditingController _address = TextEditingController(
    text: widget.server.settings.serverUrl ?? '',
  );
  late final TextEditingController _user = TextEditingController(
    text: widget.server.settings.serverUsername ?? '',
  );
  final TextEditingController _password = TextEditingController();
  final TextEditingController _code = TextEditingController();
  bool _busy = false;
  String? _error;

  /// The password was right and the account has two-step verification on:
  /// its code is asked for, from the authenticator app or a recovery code.
  bool _asking = false;
  bool _recovery = false;

  @override
  void initState() {
    super.initState();
    // Sign In waits for all three.
    _password.addListener(() => setState(() {}));
    _code.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _address.dispose();
    _user.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  bool get _ready =>
      _address.text.trim().isNotEmpty &&
      _user.text.trim().isNotEmpty &&
      _password.text.isNotEmpty &&
      (!_asking || _code.text.trim().isNotEmpty);

  Future<void> _submit() async {
    if (!_ready || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.server.signIn(
        _address.text,
        _user.text,
        _password.text,
        code: _asking ? _code.text : null,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          // Asked for the first time: no error yet, just the question.
          _error = e.twoStep && !_asking ? null : e.message;
          if (e.twoStep) {
            _asking = true;
            _code.clear();
          }
        });
      }
    }
  }

  List<Widget> _codeStep(AppLocalizations l) => <Widget>[
    Text(_recovery ? l.serverTwoStepRecoveryBody : l.serverTwoStepBody),
    const SizedBox(height: Tk.s4),
    TextField(
      key: ValueKey<bool>(_recovery),
      controller: _code,
      autofocus: true,
      autocorrect: false,
      enabled: !_busy,
      keyboardType: _recovery ? TextInputType.text : TextInputType.number,
      textCapitalization: _recovery
          ? TextCapitalization.characters
          : TextCapitalization.none,
      autofillHints: _recovery
          ? null
          : const <String>[AutofillHints.oneTimeCode],
      decoration: InputDecoration(
        labelText: _recovery ? l.serverRecoveryCode : l.serverTwoStepCode,
        hintText: _recovery ? 'XXXXX-XXXXX' : '123456',
      ),
      onSubmitted: (_) => unawaited(_submit()),
    ),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton(
        onPressed: _busy
            ? null
            : () => setState(() {
                _recovery = !_recovery;
                _code.clear();
                _error = null;
              }),
        child: Text(
          _recovery ? l.serverUseAuthenticator : l.serverUseRecoveryCode,
        ),
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(_asking ? l.serverTwoStepTitle : l.serverSignInTitle),
      content: SizedBox(
        width: 400,
        child: AutofillGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_asking)
                ..._codeStep(l)
              else ...<Widget>[
                Text(l.serverSignInBody),
                const SizedBox(height: Tk.s4),
                TextField(
                  controller: _address,
                  autofocus: _address.text.isEmpty,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  enabled: !_busy,
                  decoration: InputDecoration(
                    labelText: l.serverAddress,
                    hintText: 'remote.example.com',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: Tk.s3),
                TextField(
                  controller: _user,
                  autofocus: _address.text.isNotEmpty && _user.text.isEmpty,
                  autocorrect: false,
                  enabled: !_busy,
                  autofillHints: const <String>[AutofillHints.username],
                  decoration: InputDecoration(labelText: l.serverUsername),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: Tk.s3),
                PasswordField(
                  controller: _password,
                  autofocus: _address.text.isNotEmpty && _user.text.isNotEmpty,
                  onSubmitted: (_) => unawaited(_submit()),
                ),
              ],
              if (_error != null) ...<Widget>[
                const SizedBox(height: Tk.s3),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy
              ? null
              : _asking
              ? () => setState(() {
                  _asking = false;
                  _recovery = false;
                  _error = null;
                })
              : () => Navigator.of(context).pop(false),
          child: Text(_asking ? l.commonBack : l.commonCancel),
        ),
        FilledButton(
          onPressed: _ready && !_busy ? () => unawaited(_submit()) : null,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(_asking ? l.serverVerify : l.serverSignIn),
        ),
      ],
    );
  }
}
