import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/password_field.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import 'help_someone.dart';
import 'manage/manage_screen.dart';
import 'periscope_server.dart';
import 'server_addresses.dart';
import 'provider_logo.dart';
import '../backup/backup_settings.dart';
import 'sso_flow.dart';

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

class _SignedIn extends StatefulWidget {
  const _SignedIn(this.server);
  final PeriscopeServer server;

  @override
  State<_SignedIn> createState() => _SignedInState();
}

class _SignedInState extends State<_SignedIn> {
  PeriscopeServer get server => widget.server;

  @override
  void initState() {
    super.initState();
    // Asked once, here, of someone already signed in.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(offerWebHosts(context));
    });
  }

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
    // Its groups side by side on a wide window, as every settings page.
    return BalancedColumns(
      minColumnWidth: pageColumnWidth,
      runSpacing: 0,
      children: <Widget>[
        SettingsGroup(
          children: <Widget>[
            if (server.needsSignIn)
              SettingsRow(
                icon: Icons.lock_clock_outlined,
                iconColor: Theme.of(context).colorScheme.error,
                title: l.serverSignedOutTitle,
                subtitle: l.serverSignedOutBody(server.url ?? ''),
                trailing: FilledButton(
                  onPressed: () => unawaited(showServerSignIn(context, server)),
                  child: Text(l.serverSignInAgain),
                ),
              ),
            SettingsRow(
              icon: Icons.account_circle_outlined,
              title: server.accountName ?? server.username ?? '',
              subtitle: l.serverAccountOn(server.username ?? '', server.title),
            ),
            SettingsLink(
              icon: Icons.language_rounded,
              title: l.serverAddressesTitle,
              subtitle: server.url,
              badge: ServerAddressPill(server),
              onTap: () => unawaited(showServerAddresses(context, server)),
            ),
            SettingsRow(
              icon: error != null && !server.needsSignIn
                  ? Icons.error_outline_rounded
                  : Icons.desktop_windows_outlined,
              iconColor: error != null && !server.needsSignIn
                  ? Theme.of(context).colorScheme.error
                  : null,
              title: !server.loaded
                  ? l.serverLoading
                  : l.serverComputers(devices.length, online),
              subtitle: error != null && !server.needsSignIn
                  ? error
                  : l.serverComputersBody,
              trailing: IconButton(
                tooltip: l.serverRefresh,
                icon: const Icon(Icons.refresh_rounded, size: 20),
                onPressed: () => unawaited(server.refresh()),
              ),
            ),
          ],
        ),
        const BackupSettings().serverSyncGroup(context, server),
        SettingsGroup(
          title: l.serverGroup,
          footer: l.serverSignedInFooter,
          children: <Widget>[
            SettingsLink(
              icon: Icons.tune_rounded,
              title: l.manageTitle,
              subtitle: l.manageSummary(server.title),
              onTap: () => unawaited(ManageServerScreen.open(context)),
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
          ],
        ),
        SettingsGroup(
          children: <Widget>[
            SettingsLink(
              icon: Icons.logout_rounded,
              title: l.serverSignOut,
              onTap: () => unawaited(_signOut(context)),
            ),
          ],
        ),
      ],
    );
  }
}

/// Asks for a server's address, a username and a password, and signs in;
/// true once signed in.
Future<bool> showServerSignIn(
  BuildContext context,
  PeriscopeServer server,
) async {
  final signedIn =
      await showDialog<bool>(
        context: context,
        builder: (_) => _SignInDialog(server),
      ) ??
      false;
  // A new device on a server that keeps this person's connections.
  if (signedIn && context.mounted) {
    await offerServerRestore(context);
    if (context.mounted) await offerWebHosts(context);
  }
  return signedIn;
}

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

  /// What the server offers ([PeriscopeServer.signInOptions]), asked once
  /// the address looks complete; null until then (the password form shows).
  SignInOptions? _options;
  Timer? _ask;

  /// Waiting on the browser, for a single sign-on.
  bool _browsing = false;

  /// What the server said to a reset request.
  String? _notice;

  @override
  void initState() {
    super.initState();
    // Sign In waits for all three.
    _password.addListener(() => setState(() {}));
    _code.addListener(() => setState(() {}));
    if (_address.text.trim().isNotEmpty) _askOptions(at: Duration.zero);
  }

  /// Asks the address what it offers, a moment after typing stops.
  void _askOptions({Duration at = const Duration(milliseconds: 600)}) {
    _ask?.cancel();
    final address = _address.text.trim();
    if (address.length < 4 ||
        !address.contains('.') && !address.contains(':')) {
      if (_options != null) setState(() => _options = null);
      return;
    }
    _ask = Timer(at, () async {
      final found = await widget.server.signInOptions(address);
      final fresh = found != null && await widget.server.setupNeeded(address);
      if (mounted && _address.text.trim() == address) {
        setState(() {
          _options = found;
          _newServer = fresh;
        });
      }
    });
  }

  Future<void> _sso(SsoProvider provider) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _browsing = true;
      _error = null;
    });
    try {
      final token = await SsoFlow.instance.run(_address.text, provider);
      await widget.server.signInWithToken(_address.text, token);
      if (mounted) Navigator.of(context).pop(true);
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _browsing = false;
          _error = e.message;
        });
      }
    }
  }

  /// Where the address is a new server: a first account, with its setup code.
  bool _newServer = false;

  Future<void> _join({bool setup = false}) async {
    final signedIn = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _JoinDialog(widget.server, address: setup ? _address.text : null),
    );
    if (signedIn == true && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _forgot() async {
    final sent = await showDialog<String>(
      context: context,
      builder: (_) =>
          _ForgotDialog(widget.server, _address.text, initial: _user.text),
    );
    if (sent != null && mounted) setState(() => _notice = sent);
  }

  @override
  void dispose() {
    _ask?.cancel();
    unawaited(SsoFlow.instance.cancel());
    _address.dispose();
    _user.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  bool get _passwordForm => _options?.passwordLogin ?? true;

  bool get _ready =>
      _passwordForm &&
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
                  onChanged: (_) {
                    setState(() {});
                    _askOptions();
                  },
                ),
                if (_options case final options?
                    when options.providers.isNotEmpty) ...<Widget>[
                  const SizedBox(height: Tk.s4),
                  for (final provider in options.providers) ...<Widget>[
                    OutlinedButton.icon(
                      icon:
                          providerLogo(provider.logo) ??
                          const Icon(Icons.login_rounded, size: 18),
                      label: Text(l.serverSsoContinue(provider.name)),
                      onPressed: _busy ? null : () => unawaited(_sso(provider)),
                    ),
                    const SizedBox(height: Tk.s2),
                  ],
                  if (_browsing)
                    Text(
                      l.serverSsoWaiting,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  if (options.passwordLogin) ...<Widget>[
                    const SizedBox(height: Tk.s2),
                    Center(child: Text(l.serverSsoOr)),
                  ],
                ],
                if (_passwordForm) ...<Widget>[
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
                    autofocus:
                        _address.text.isNotEmpty && _user.text.isNotEmpty,
                    onSubmitted: (_) => unawaited(_submit()),
                  ),
                  if (_options?.canReset ?? false)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: _busy ? null : () => unawaited(_forgot()),
                        child: Text(l.serverForgotPassword),
                      ),
                    ),
                ],
              ],
              if (_newServer)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: _busy
                        ? null
                        : () => unawaited(_join(setup: true)),
                    child: Text(l.serverSetupThis),
                  ),
                )
              else
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: _busy ? null : () => unawaited(_join()),
                    child: Text(l.serverHaveLink),
                  ),
                ),
              if (_notice != null && _error == null) ...<Widget>[
                const SizedBox(height: Tk.s3),
                Text(_notice!),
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
        if (_passwordForm)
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

/// Uses an invite or reset link pasted in, or makes a new server's first
/// account: one form with the fields each needs. Pops true once signed in.
class _JoinDialog extends StatefulWidget {
  const _JoinDialog(this.server, {this.address});
  final PeriscopeServer server;

  /// Set: the server at this address is new, and this makes its first
  /// account. Null: an invite or reset link is pasted.
  final String? address;

  @override
  State<_JoinDialog> createState() => _JoinDialogState();
}

class _JoinDialogState extends State<_JoinDialog> {
  final TextEditingController _link = TextEditingController();
  final TextEditingController _code = TextEditingController();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _again = TextEditingController();
  InviteLink? _found;
  bool _busy = false;
  String? _error;

  bool get _setup => widget.address != null;
  bool get _reset => _found?.kind == 'reset';

  @override
  void initState() {
    super.initState();
    for (final c in <TextEditingController>[
      _link,
      _code,
      _name,
      _username,
      _password,
      _again,
    ]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _link,
      _code,
      _name,
      _username,
      _password,
      _again,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _formReady =>
      _password.text.length >= 10 &&
      _password.text == _again.text &&
      (_reset ||
          (_name.text.trim().isNotEmpty && _username.text.trim().isNotEmpty)) &&
      (!_setup || _code.text.trim().isNotEmpty);

  Future<void> _look() async {
    if (_busy || _link.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final found = await widget.server.inviteInfo(_link.text);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _found = found;
        if (found.used || !found.usable) {
          _error = found.used
              ? context.l10n.serverLinkUsed(found.by)
              : context.l10n.serverLinkExpired(found.by);
          _found = null;
        }
      });
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _submit() async {
    if (!_formReady || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_setup) {
        await widget.server.setUp(
          widget.address!,
          code: _code.text,
          name: _name.text,
          username: _username.text,
          password: _password.text,
        );
      } else {
        await widget.server.acceptInvite(
          _found!,
          name: _name.text,
          username: _username.text,
          password: _password.text,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Widget _field(
    TextEditingController c,
    String label, {
    bool secret = false,
    bool autofocus = false,
    TextInputType? type,
  }) => Padding(
    padding: const EdgeInsets.only(top: Tk.s3),
    child: secret
        ? PasswordField(controller: c, labelText: label)
        : TextField(
            controller: c,
            autofocus: autofocus,
            autocorrect: false,
            enabled: !_busy,
            keyboardType: type,
            decoration: InputDecoration(labelText: label),
          ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final asking = !_setup && _found == null;
    return AlertDialog(
      title: Text(
        _setup
            ? l.serverSetupTitle
            : _reset
            ? l.serverLinkResetTitle
            : l.serverLinkTitle,
      ),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (asking) ...<Widget>[
                Text(l.serverLinkBody),
                _field(
                  _link,
                  l.serverLinkField,
                  autofocus: true,
                  type: TextInputType.url,
                ),
              ] else ...<Widget>[
                Text(
                  _setup
                      ? l.serverSetupBody
                      : _reset
                      ? l.serverLinkResetBody(_found!.person)
                      : l.serverLinkInvitedBody(_found!.by),
                ),
                if (_setup) _field(_code, l.serverSetupCode, autofocus: true),
                if (!_reset) ...<Widget>[
                  _field(_name, l.serverYourName),
                  _field(_username, l.serverUsername),
                ],
                _field(
                  _password,
                  _reset ? l.serverNewPassword : l.serverPasswordLabel,
                  secret: true,
                ),
                _field(_again, l.serverPasswordAgain, secret: true),
                Padding(
                  padding: const EdgeInsets.only(top: Tk.s2),
                  child: Text(
                    l.serverPasswordHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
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
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: _busy
              ? null
              : asking
              ? (_link.text.trim().isEmpty ? null : () => unawaited(_look()))
              : (_formReady ? () => unawaited(_submit()) : null),
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(asking ? l.commonContinue : l.serverLinkJoin),
        ),
      ],
    );
  }
}

/// Asks the server to email a reset link.
class _ForgotDialog extends StatefulWidget {
  const _ForgotDialog(this.server, this.address, {required this.initial});
  final PeriscopeServer server;
  final String address;
  final String initial;

  @override
  State<_ForgotDialog> createState() => _ForgotDialogState();
}

class _ForgotDialogState extends State<_ForgotDialog> {
  late final TextEditingController _who = TextEditingController(
    text: widget.initial,
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _who.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_who.text.trim().isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final said = await widget.server.forgotPassword(
        widget.address,
        _who.text,
      );
      if (mounted) Navigator.of(context).pop(said);
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(l.serverForgotTitle),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l.serverForgotBody),
            const SizedBox(height: Tk.s4),
            TextField(
              controller: _who,
              autofocus: true,
              autocorrect: false,
              enabled: !_busy,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(labelText: l.serverForgotWho),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => unawaited(_send()),
            ),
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
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: _who.text.trim().isEmpty || _busy
              ? null
              : () => unawaited(_send()),
          child: Text(l.serverForgotSend),
        ),
      ],
    );
  }
}
