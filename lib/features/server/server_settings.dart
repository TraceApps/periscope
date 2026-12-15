import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/widgets/adaptive.dart';

import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_field.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import 'help_someone.dart';
import 'manage/manage_common.dart' show untilText;
import 'helper_invite_dialog.dart';
import 'helper_invite_link.dart';
import 'periscope_server.dart';
import 'strength_meter.dart';
import 'server_addresses.dart';
import 'provider_logo.dart';
import '../backup/backup_settings.dart';
import 'plain_http.dart';
import 'manage/backups_screen.dart' show askBackupPassphrase;
import '../lock/app_lock.dart' show leavingBriefly;
import 'sso_flow.dart';
import '../../core/widgets/toast.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/spinner.dart';
import '../../core/widgets/dialog_motion.dart';

/// Account, signed out: signing in to a Periscope Server.
class ServerSettings extends StatelessWidget {
  const ServerSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final server = AppScope.of(context).server;
    if (server == null) return const SizedBox.shrink();
    return _SignedOut(server);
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
          icon: PsIcons.hardDrives,
          title: l.serverNotSignedIn,
          subtitle: l.serverNotSignedInBody,
        ),
        SettingsLink(
          icon: PsIcons.signIn,
          title: l.serverSignIn,
          onTap: () => unawaited(showServerSignIn(context, server)),
        ),
      ],
    );
  }
}

/// Asks before signing out of [server], then signs out.
Future<void> confirmServerSignOut(
  BuildContext context,
  PeriscopeServer server,
) async {
  final l = context.l10n;
  final go = await showPsDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: DialogTitle(l.serverSignOutTitle),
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

/// Account's first word while this device's sign-in has run out: Sign In
/// Again. Nothing otherwise.
Widget serverSignedOutBanner(BuildContext context, PeriscopeServer server) {
  final l = context.l10n;
  if (!server.needsSignIn) return const SizedBox.shrink();
  return SettingsGroup(
    children: <Widget>[
      SettingsRow(
        icon: PsIcons.clockCountdown,
        iconColor: Theme.of(context).colorScheme.error,
        title: l.serverSignedOutTitle,
        subtitle: l.serverSignedOutBody(server.url ?? ''),
        trailing: FilledButton(
          onPressed: () => unawaited(showServerSignIn(context, server)),
          child: Text(l.serverSignInAgain),
        ),
      ),
    ],
  );
}

/// Account's group for the server itself, the app's alone (a browser is
/// already at it): where it is, Help Someone and the web console.
Widget serverLinksGroup(BuildContext context, PeriscopeServer server) {
  final l = context.l10n;
  return SettingsGroup(
    title: l.serverGroup,
    children: <Widget>[
      SettingsLink(
        icon: PsIcons.mapPin,
        title: l.serverAddressesTitle,
        subtitle: server.url,
        badge: ServerAddressPill(server),
        onTap: () => unawaited(showServerAddresses(context, server)),
      ),
      SettingsLink(
        icon: PsIcons.headset,
        title: l.serverHelpSomeone,
        subtitle: l.serverHelpSomeoneBody,
        onTap: () => unawaited(showHelpSomeone(context, server)),
      ),
      SettingsLink(
        icon: PsIcons.browser,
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
  );
}

/// Account's last group: signing out of [server].
Widget serverSignOutGroup(BuildContext context, PeriscopeServer server) =>
    SettingsGroup(
      children: <Widget>[
        SettingsLink(
          icon: PsIcons.signOut,
          title: context.l10n.serverSignOut,
          onTap: () => unawaited(confirmServerSignOut(context, server)),
        ),
      ],
    );

/// Asks for a server's address, a username and a password, and signs in;
/// true once signed in.
Future<bool> showServerSignIn(
  BuildContext context,
  PeriscopeServer server,
) async {
  final signedIn =
      await showPsDialog<bool>(
        context: context,
        builder: (_) => _SignInDialog(server),
      ) ??
      false;
  // A helper invite opened signed out: on to it now, as the web console
  // goes back to the link after signing in (the hosts' restore is offered
  // the next time instead).
  final invite = signedIn ? server.takePendingInvite() : null;
  server.pendingInvite = null;
  if (invite != null && context.mounted) {
    await showHelperInvite(context, server, link: invite);
    return signedIn;
  }
  // A new device on a server that keeps this person's connections. (Showing
  // its hosts in the web console is offered on Account, as a card.)
  if (signedIn && context.mounted) await offerServerRestore(context);
  return signedIn;
}

/// The server's own setup link pasted in (http://host:port/setup#CODE):
/// the server's address, and its setup code for Set Up This New Server.
/// Anything else is the address as typed.
({String address, String? code}) splitSetupLink(String text) {
  final m = RegExp(r'^(.*?)/setup#([0-9A-Za-z]{5}(?:-[0-9A-Za-z]{5})+)$')
      .firstMatch(text.trim());
  return m == null
      ? (address: text.trim(), code: null)
      : (address: m.group(1)!, code: m.group(2)!.toUpperCase());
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
  // Back in the code after a wrong one (busy, the field let it go).
  final FocusNode _codeFocus = FocusNode();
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
    _code.addListener(_typed);
    if (_address.text.trim().isNotEmpty) _askOptions(at: Duration.zero);
  }

  /// The authenticator's sixth digit sends it, spaces and all (some apps
  /// show "123 456"), once per code: a wrong one waits for a new one.
  String _sentFor = '';
  void _typed() {
    setState(() {});
    final digits = _code.text.replaceAll(RegExp(r'\s'), '');
    if (_asking &&
        !_recovery &&
        !_busy &&
        digits != _sentFor &&
        RegExp(r'^\d{6}$').hasMatch(digits)) {
      _sentFor = digits;
      unawaited(_submit());
    }
  }

  static ({String address, String? code}) _split(String text) =>
      splitSetupLink(text);

  /// Asks the address what it offers, a moment after typing stops.
  void _askOptions({Duration at = const Duration(milliseconds: 600)}) {
    _ask?.cancel();
    final address = _split(_address.text).address;
    if (address.length < 4 ||
        !address.contains('.') && !address.contains(':')) {
      if (_options != null || _serverName != null) {
        setState(() {
          _options = null;
          _serverName = null;
        });
      }
      return;
    }
    _ask = Timer(at, () async {
      final found = await widget.server.signInOptions(address);
      final setup = found == null
          ? null
          : await widget.server.setupInfo(address);
      if (mounted && _split(_address.text).address == address) {
        setState(() {
          _options = found;
          _newServer = setup?.needed ?? false;
          _serverName = setup?.name;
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
      final token = await SsoFlow.instance.run(
        _split(_address.text).address,
        provider,
      );
      await widget.server.signInWithToken(_split(_address.text).address, token);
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

  /// The server's name, once the address has answered and it has one.
  String? _serverName;

  Future<void> _join({bool setup = false}) async {
    final signedIn = await showPsDialog<Object>(
      context: context,
      builder: (_) => _JoinDialog(
        widget.server,
        address: setup ? _split(_address.text).address : null,
        code: setup ? _split(_address.text).code : null,
      ),
    );
    // A helper invite pasted in: signing in to its server comes first
    // (said above the form), then it opens.
    if (signedIn is HelperInviteLink && mounted) {
      setState(() => _address.text = signedIn.base);
      _askOptions(at: Duration.zero);
      return;
    }
    if (signedIn == true && mounted) Navigator.of(context).pop(true);
    // Restored from a backup instead: no longer a new server, so the
    // address is asked again (signing in is next).
    if (setup && signedIn != true && mounted) _askOptions(at: Duration.zero);
  }

  Future<void> _forgot() async {
    if (!(_options?.canReset ?? false)) {
      final l = context.l10n;
      await showPsDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: DialogTitle(l.serverForgotTitle),
          content: DialogWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(l.serverForgotNoEmail),
                const SizedBox(height: Tk.s3),
                SelectableText(
                  l.serverForgotOwner,
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l.loginBackToSignIn),
            ),
          ],
        ),
      );
      return;
    }
    final sent = await showPsDialog<String>(
      context: context,
      builder: (_) => _ForgotDialog(
        widget.server,
        _split(_address.text).address,
        initial: _user.text,
      ),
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
    _codeFocus.dispose();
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
        _split(_address.text).address,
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
          } else {
            // Not the code turned down (no answer, say): it can go again.
            _sentFor = '';
          }
        });
        if (e.twoStep) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _codeFocus.requestFocus();
          });
        }
      }
    }
  }

  /// The page's main button, full width as the web console's sign-in
  /// card has it: off until what it needs is filled, a spinner beside its
  /// word while it works.
  Widget _mainButton(String label) => FilledButton(
    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(Tk.minTap)),
    onPressed: _ready && !_busy ? () => unawaited(_submit()) : null,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (_busy) ...<Widget>[
          const SizedBox.square(
            dimension: 16,
            child: PsSpinner(strokeWidth: 2),
          ),
          const SizedBox(width: Tk.s2),
        ],
        Text(label),
      ],
    ),
  );

  /// What went wrong (or what the server said to a reset request), above
  /// the main button, as the web's.
  List<Widget> _said(BuildContext context) => <Widget>[
    if (_notice != null && _error == null) ...<Widget>[
      Text(_notice!),
      const SizedBox(height: Tk.s3),
    ],
    if (_error != null) ...<Widget>[
      Semantics(
        liveRegion: true,
        child: Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
      const SizedBox(height: Tk.s3),
    ],
  ];

  List<Widget> _codeStep(AppLocalizations l) => <Widget>[
    Text(_recovery ? l.serverTwoStepRecoveryBody : l.serverTwoStepBody),
    const SizedBox(height: Tk.s4),
    LabeledField(
      label: _recovery ? l.serverRecoveryCode : l.serverTwoStepCode,
      child: TextField(
        key: ValueKey<bool>(_recovery),
        controller: _code,
        focusNode: _codeFocus,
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
          hintText: _recovery ? 'XXXXX-XXXXX' : '123456',
        ),
        onSubmitted: (_) => unawaited(_submit()),
      ),
    ),
    const SizedBox(height: Tk.s4),
    ..._said(context),
    _mainButton(l.serverVerify),
    const SizedBox(height: Tk.s2),
    TextButton(
      onPressed: _busy
          ? null
          : () => setState(() {
              _recovery = !_recovery;
              _code.clear();
              _error = null;
              _sentFor = '';
            }),
      child: Text(
        _recovery ? l.serverUseAuthenticator : l.serverUseRecoveryCode,
      ),
    ),
    // Back, quietly under the rest, as the web's.
    TextButton(
      style: TextButton.styleFrom(
        foregroundColor: PsColors.of(context).textSecondary,
      ),
      onPressed: _busy
          ? null
          : () => setState(() {
              _asking = false;
              _recovery = false;
              _error = null;
              _sentFor = '';
            }),
      child: Text(l.commonBack),
    ),
  ];

  /// "or" between the providers and the password, on a rule, as the web's.
  Widget _or(AppLocalizations l) {
    final c = PsColors.of(context);
    return Row(
      children: <Widget>[
        Expanded(child: Divider(color: c.border, height: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tk.s3),
          child: Text(l.serverSsoOr, style: TypeRoles.meta.style(c.textFaint)),
        ),
        Expanded(child: Divider(color: c.border, height: 1)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final address = _split(_address.text).address;
    return AlertDialog(
      // A phone's margins as the web console's (16): room for the fields.
      insetPadding: MediaQuery.sizeOf(context).width < pageHeaderCompactWidth
          ? const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s6)
          : null,
      title: DialogTitle(
        _asking ? l.serverTwoStepTitle : l.serverSignInTitle,
        onClose: _busy ? () {} : null,
      ),
      // Scrolls on a short screen (a phone on its side, a small window).
      content: DialogWidth(
        child: AutofillGroup(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (_asking)
                  ..._codeStep(l)
                else ...<Widget>[
                  Text(l.serverSignInBody),
                  if (widget.server.pendingInvite case final invite?) ...<Widget>[
                    const SizedBox(height: Tk.s3),
                    Text(
                      l.helperInviteSignInFirst(
                        invite.base.replaceFirst(RegExp(r'^https?://'), ''),
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                  const SizedBox(height: Tk.s4),
                  LabeledField(
                    label: l.serverAddress,
                    child: TextField(
                      controller: _address,
                      autofocus: address.isEmpty,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      enabled: !_busy,
                      decoration: InputDecoration(
                        hintText: 'remote.example.com',
                        // The server's name, once it has answered, as the
                        // web console's sign-in shows it.
                        suffixIcon: _serverName == null
                            ? null
                            : Icon(
                                PsIcons.checkCircle,
                                size: 18,
                                color: c.reachable,
                              ),
                      ),
                      onChanged: (_) {
                        setState(() {});
                        _askOptions();
                      },
                    ),
                  ),
                  if (_serverName case final name?)
                    Padding(
                      padding: const EdgeInsets.only(top: Tk.s2),
                      child: Row(
                        children: <Widget>[
                          Icon(PsIcons.hardDrives, size: 16, color: c.textSecondary),
                          const SizedBox(width: Tk.s2),
                          Expanded(
                            child: Text(
                              name,
                              overflow: TextOverflow.ellipsis,
                              style: TypeRoles.meta.style(
                                c.textSecondary,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  PlainHttpNote(address),
                  if (_options case final options?
                      when options.providers.isNotEmpty) ...<Widget>[
                    const SizedBox(height: Tk.s4),
                    for (final provider in options.providers) ...<Widget>[
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(Tk.minTap),
                        ),
                        icon:
                            providerLogo(provider.logo) ??
                            const Icon(PsIcons.sealCheck, size: 18),
                        label: Text(l.serverSsoContinue(provider.name)),
                        onPressed: _busy
                            ? null
                            : () => unawaited(_sso(provider)),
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
                      _or(l),
                    ],
                  ],
                  if (_passwordForm) ...<Widget>[
                    const SizedBox(height: Tk.s4),
                    LabeledField(
                      label: l.serverUsername,
                      child: TextField(
                        controller: _user,
                        autofocus: address.isNotEmpty && _user.text.isEmpty,
                        autocorrect: false,
                        enabled: !_busy,
                        autofillHints: const <String>[AutofillHints.username],
                        decoration: InputDecoration(),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(height: Tk.s4),
                    PasswordField(
                      controller: _password,
                      autofocus: address.isNotEmpty && _user.text.isNotEmpty,
                      onSubmitted: (_) => unawaited(_submit()),
                    ),
                    const SizedBox(height: Tk.s5),
                    ..._said(context),
                    _mainButton(l.serverSignIn),
                  ] else ...<Widget>[
                    const SizedBox(height: Tk.s3),
                    ..._said(context),
                  ],
                  const SizedBox(height: Tk.s2),
                  // The other ways in, as links under Sign In: Forgot (once
                  // the server has said whether it can mail a link), and an
                  // invite, a reset link or a new server.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    children: <Widget>[
                      if (_passwordForm && _options != null)
                        TextButton(
                          onPressed: _busy ? null : () => unawaited(_forgot()),
                          child: Text(l.serverForgotPassword),
                        ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => unawaited(_join(setup: _newServer)),
                        child: Text(
                          _newServer ? l.serverSetupThis : l.serverHaveLink,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Uses an invite or reset link pasted in, or makes a new server's first
/// account: one form with the fields each needs. Pops true once signed in.
class _JoinDialog extends StatefulWidget {
  const _JoinDialog(this.server, {this.address, this.code});
  final PeriscopeServer server;

  /// The setup code, when it came with the server's setup link.
  final String? code;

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
  InviteLink? _found;
  bool _busy = false;
  String? _error;

  bool get _setup => widget.address != null;
  bool get _reset => _found?.kind == 'reset';

  /// The server holds out for strong passwords: the hint says so, as the
  /// web's pages do (asked up front, and kept by the strength judge).
  bool _strongAsked = false;

  /// The setup code came with the link: said, with Change to type another
  /// (as the web's setup page).
  bool _editingCode = false;

  Future<void> _askStrong(String address) async {
    final strong = await widget.server.strongPasswords(address);
    if (strong != null && mounted) setState(() => _strongAsked = strong);
  }

  @override
  void initState() {
    super.initState();
    if (widget.address case final address?) unawaited(_askStrong(address));
    if (widget.code case final code?) _code.text = code;
    for (final c in <TextEditingController>[
      _link,
      _code,
      _name,
      _username,
      _password,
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
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Strong enough for this server (StrengthMeter), where it asks.
  bool _strongOk = true;

  bool get _formReady =>
      _password.text.length >= 10 &&
      _strongOk &&
      (_reset ||
          (_name.text.trim().isNotEmpty && _username.text.trim().isNotEmpty)) &&
      (!_setup || _code.text.trim().isNotEmpty);

  Future<void> _look() async {
    if (_busy || _link.text.trim().isEmpty) return;
    // A helper invite (Invite a Helper) rather than an account's: signing
    // in to its server comes first, then it opens.
    if (HelperInviteLink.parse(_link.text) case final helper?) {
      widget.server.pendingInvite = helper;
      Navigator.of(context).pop(helper);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final found = await widget.server.inviteInfo(_link.text);
      if (!mounted) return;
      if (found.usable && !found.used) unawaited(_askStrong(found.base));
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
      if (!mounted) return;
      // The password is set, and the server wants it signed in with (two-
      // step verification): not an error. Said, and the dialog closes.
      if (e.data?['sign_in'] == true) {
        ScaffoldMessenger.of(context).toast(e.message, error: true);
        Navigator.of(context).pop(false);
        return;
      }
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  /// What a restore from a backup is doing (restoring, then restarting),
  /// said under the form as the web's setup page does; null when none is.
  String? _restoring;

  /// Restore from a Backup Instead: a server being moved or rebuilt starts
  /// from a backup, as on the web's setup page. The code proves it's the
  /// owner, so it's asked for before the file.
  Future<void> _pickBackup() async {
    if (_busy) return;
    if (_code.text.trim().isEmpty) {
      setState(() => _error = context.l10n.setupCodeFirst);
      return;
    }
    final file = await leavingBriefly(() => openFile());
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (mounted) await _fromBackup(bytes);
  }

  /// Sends [bytes] to restore from; a locked backup asks for its passphrase
  /// and is sent again with it (asked again, saying why, when it doesn't
  /// open it). Once the server is back, this closes and says to sign in.
  Future<void> _fromBackup(Uint8List bytes, [String? passphrase]) async {
    final l = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
      _restoring = l.setupRestoring;
    });
    try {
      await widget.server.setupRestore(
        widget.address!,
        code: _code.text,
        backup: bytes,
        passphrase: passphrase,
      );
      if (!mounted) return;
      setState(() => _restoring = l.bkRestarting);
      final back = await widget.server.answersAgain(widget.address!);
      if (!mounted) return;
      if (back) {
        ScaffoldMessenger.of(context).toast(l.bkRestored);
        Navigator.of(context).pop(false);
        return;
      }
      setState(() {
        _busy = false;
        _restoring = null;
        _error = l.bkNotBack;
      });
    } on ServerException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _restoring = null;
      });
      if (e.status == 428) {
        final typed = await askBackupPassphrase(
          context,
          why: passphrase == null ? null : e.message,
        );
        if (typed != null && typed.isNotEmpty && mounted) {
          await _fromBackup(bytes, typed);
        }
        return;
      }
      setState(() {
        _error = e.message;
        // A code from an earlier start (it's new each time): the field
        // shows, to type the one in the log now.
        if (e.status == 403) _editingCode = true;
      });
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
        : LabeledField(
            label: label,
            child: TextField(
              controller: c,
              autofocus: autofocus,
              autocorrect: false,
              enabled: !_busy,
              keyboardType: type,
              decoration: InputDecoration(),
            ),
          ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final asking = !_setup && _found == null;
    return AlertDialog(
      title: DialogTitle(
        _setup
            ? l.serverSetupTitle
            : _reset
            ? l.serverLinkResetTitle
            : l.serverLinkTitle,
      ),
      content: DialogWidth(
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
                      // An admin's invite says so, as the web's page.
                      : _found!.role == 'admin'
                      ? l.inviteInvitedAdminBody(_found!.by)
                      : l.serverLinkInvitedBody(_found!.by),
                ),
                // The code from a pasted setup link is in already: said,
                // with Change, and on to the name.
                if (_setup && widget.code != null && !_editingCode)
                  Padding(
                    padding: const EdgeInsets.only(top: Tk.s3),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          l.setupCodeFromLink,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        TextButton(
                          onPressed: () => setState(() => _editingCode = true),
                          child: Text(l.manageChange),
                        ),
                      ],
                    ),
                  )
                else if (_setup)
                  Padding(
                    padding: const EdgeInsets.only(top: Tk.s3),
                    child: LabeledField(
                      label: l.serverSetupCode,
                      child: TextField(
                        controller: _code,
                        autofocus: true,
                        autocorrect: false,
                        enabled: !_busy,
                        decoration: InputDecoration(
                          // Where it is, as the web's setup page says it.
                          helperText: l.setupCodeHint('docker logs periscope'),
                          helperMaxLines: 4,
                        ),
                      ),
                    ),
                  ),
                if (!_reset) ...<Widget>[
                  _field(
                    _name,
                    l.serverYourName,
                    autofocus: _setup && widget.code != null,
                  ),
                  _field(_username, l.serverUsername),
                ],
                // A new server: its address (the link field is empty then).
                PlainHttpNote(widget.address ?? _link.text),
                _field(
                  _password,
                  _reset ? l.serverNewPassword : l.serverPasswordLabel,
                  secret: true,
                ),
                StrengthMeter(
                  password: _password,
                  judge: (pw) async {
                    final r = await widget.server.passwordStrength(
                      widget.address ?? _found!.base,
                      pw,
                      mine: <String>[_name.text, _username.text],
                      // A reset: the server counts its person's own.
                      token: _reset ? _found!.token : null,
                    );
                    if (r != null && r.required != _strongAsked && mounted) {
                      setState(() => _strongAsked = r.required);
                    }
                    return r;
                  },
                  also: <Listenable>[_name, _username],
                  onOk: (ok) => setState(() => _strongOk = ok),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: Tk.s2),
                  child: Text(
                    _strongAsked
                        ? l.accountPasswordHintStrong
                        : l.serverPasswordHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                // When the link stops working, as the web's page ends.
                if (_found?.expires case final expires? when !_setup)
                  Padding(
                    padding: const EdgeInsets.only(top: Tk.s3),
                    child: Text(
                      l.joinWorksOnce(untilText(context, expires)),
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
              if (_restoring case final doing?) ...<Widget>[
                const SizedBox(height: Tk.s3),
                Row(
                  children: <Widget>[
                    const SizedBox.square(
                      dimension: 16,
                      child: PsSpinner(strokeWidth: 2),
                    ),
                    const SizedBox(width: Tk.s2),
                    Expanded(
                      child: Text(
                        doing,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
              // A server being moved or rebuilt: from a backup instead, as
              // the web's setup page offers under its form.
              if (_setup) ...<Widget>[
                const SizedBox(height: Tk.s2),
                Center(
                  child: TextButton(
                    onPressed: _busy ? null : () => unawaited(_pickBackup()),
                    child: Text(l.setupRestoreInstead),
                  ),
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
          child: _busy && _restoring == null
              ? const SizedBox.square(
                  dimension: 18,
                  child: PsSpinner(strokeWidth: 2),
                )
              : Text(
                  asking
                      ? l.commonContinue
                      : _reset
                      ? l.serverLinkSetPassword
                      : l.serverLinkCreateAccount,
                ),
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
      title: DialogTitle(l.serverForgotTitle),
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l.serverForgotBody),
            const SizedBox(height: Tk.s4),
            LabeledField(
              label: l.serverForgotWho,
              child: TextField(
                controller: _who,
                autofocus: true,
                autocorrect: false,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => unawaited(_send()),
              ),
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
